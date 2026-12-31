import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';

import 'fake_server.dart';

/// The same rules as forms.test.ts, FormTests.swift and FormTest.kt.
void main() {
  late FakeServer server;
  late HyperApp app;
  setUp(() => server = FakeServer());

  /// An app with one screen.
  Future<void> start(String screen, {String shell = '<app href="/form"/>'}) async {
    server
      ..on('GET /', shell)
      ..on('GET /form', screen);
    app = HyperApp(
      cache: ScreenCache(MemoryStorage()),
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: Registry().inputs,
      catalogs: ['core/1'],
    );
    await app.start();
  }

  Screen visible() => app.visibleScreen!;
  Element find(String id) => visible().content!.first((each) => each.id == id)!;
  Element named(String name) => visible().content!.first((each) => each['name'] == name)!;
  Future<void> tap(String id) => app.tap(find(id), visible());

  test('a hidden value is sent, and an update can change it', () async {
    await start('''
      <screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list>
      <button id="save" submit=""/></form></screen>''');
    server.on('POST /save', '<update target="#version" value="8"/>');
    await tap('save');
    await tap('save');
    expect(server.requests.skip(2), ['POST /save version=7&name=', 'POST /save version=8&name=']);
    expect(app.save(), isNot(contains('version')));
  });

  Future<void> wait(int time) => Future<void>.delayed(Duration(milliseconds: time));
  const pause = Duration(milliseconds: 20);

  test('an input can send its whole form', () async {
    await start('''
      <screen><form post="/save"><hidden name="id" value="7"/><text-field name="start" get="/times" include="form" target="#end"/>
      <text-field name="title"/></form><text id="end"/></screen>''');
    server.on('GET /times?id=7&start=9&title=Tea', '<text id="end">10</text>');
    app
      ..enter('Tea', named('title'), visible())
      ..enter('9', named('start'), visible());
    await wait(20);
    expect(server.requests.last, 'GET /times?id=7&start=9&title=Tea');
    expect(find('end').text, '10');
  });

  test('a form asks when an input changes, once the typing pauses', () async {
    await start(
      '<screen><form post="/price" trigger="change" target="#price"><text-field name="a"/><text-field name="b"/></form><text id="price"/></screen>',
    );
    server.on('POST /price', '<text id="price">3</text>');
    app
      ..enter('1', named('a'), visible(), delay: pause)
      ..enter('2', named('b'), visible(), delay: pause);
    await wait(60);
    expect(server.requests.skip(2), ['POST /price a=1&b=2']);
    expect(find('price').text, '3');
  });

  test('an answer keeps what was typed while it was on its way', () async {
    await start('''
      <screen><form id="f"><text-field name="a" post="/calc" include="form" target="#f"/><text-field name="b"/>
      <text-field name="p" kind="password"/></form></screen>''');
    server.on(
      'POST /calc',
      '<form id="f"><text-field name="a" value="10"/><text-field name="b" value="old"/><text-field name="p" kind="password"/></form>',
    );
    server.during['POST /calc'] = () async => app.enter('new', named('b'), visible());
    app
      ..enter('secret', named('p'), visible())
      ..enter('1', named('a'), visible());
    await wait(20);
    expect(
      [
        for (final name in ['a', 'b', 'p']) app.value(named(name), visible()),
      ],
      ['10', 'new', 'secret'],
    );
  });

  test('a change is sent even if an answer replaced its form meanwhile', () async {
    await start(
      '<screen><form post="/price" trigger="change" target="this"><text-field name="a"/><text-field name="b"/></form></screen>',
    );
    server.on(
      'POST /price',
      '<form post="/price" trigger="change" target="this"><text-field name="a" value="1"/><text-field name="b"/></form>',
    );
    server.during['POST /price'] = () async => app.enter('2', named('b'), visible(), delay: pause);
    app.enter('1', named('a'), visible());
    await wait(80);
    expect(server.requests.last, 'POST /price a=1&b=2');
    expect(server.requests, hasLength(4));
  });

  test('a submit button can have its own address', () async {
    await start('''
      <screen><form id="order" post="/price" trigger="change" target="#price"><text-field name="a"/></form>
      <text id="price"/><button id="buy" submit="order" post="/orders" target="this"/></screen>''');
    server.on('POST /orders', '<text id="buy">Thanks</text>');
    app.enter('1', named('a'), visible(), delay: pause);
    await tap('buy');
    await wait(50);
    expect(server.requests.skip(2), ['POST /orders a=1']);
    expect(find('buy').text, 'Thanks');
  });

  // Unsaved changes

  /// A sheet with a guarded form, over the first screen.
  Future<void> openGuarded() async {
    await start('''
      <screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>''');
    server
      ..on('GET /edit', '''
      <screen title="Edit"><button id="cancel" close="sheet"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><hidden name="v" value="1"/><text-field name="a" value="x"/></form>
      <button id="save" submit="f"/></screen>''')
      ..on('GET /more', '<screen title="More"/>');
    await tap('edit');
  }

  String? question() => visible().confirming?['confirm'];
  Future<void> closeSheet() => app.dismiss(over: app.single!);
  Future<void> agree() => app.perform(visible().confirming!, visible());

  test('a form with changes asks before it is closed', () async {
    await openGuarded();
    app.enter('y', named('a'), visible());
    await tap('cancel');
    expect(question(), 'Discard changes?');
    expect(visible().title, 'Edit');
    visible().confirming = null;
    // Also from a screen on top of it.
    await tap('more');
    await closeSheet();
    expect(question(), 'Discard changes?');
    await agree();
    expect(visible().title, 'Home');
  });

  test('going back in a stack asks too', () async {
    await openGuarded();
    server.on('GET /more', '<screen title="More"><form guard="Sure?"><text-field name="b"/></form></screen>');
    await tap('more');
    app.enter('y', named('b'), visible());
    await app.back();
    expect(question(), 'Sure?');
    await agree();
    expect(visible().title, 'Edit');
  });

  test('a link asks if it closes a form, and not if it opens on top', () async {
    await openGuarded();
    app.enter('y', named('a'), visible());
    await app.openLink('/more');
    expect((visible().title, question()), ('More', null));
    final before = server.requests.length;
    await app.openLink('/form');
    expect((visible().title, question()), ('More', 'Discard changes?'));
    expect(server.requests, hasLength(before));
    await agree();
    expect(visible().title, 'Home');
    expect(server.requests.skip(before), ['GET /form']);
  });

  test('another tab, and what the server opens, lose nothing and ask nothing', () async {
    await start(
      '<screen title="Form"><form guard="Sure?"><text-field name="a"/></form></screen>',
      shell: '<app><tab id="form" href="/form"/><tab id="more" href="/more"/></app>',
    );
    server.on('GET /more', '<screen title="More"/>');
    app.enter('y', named('a'), visible());
    await app.select('more');
    expect((visible().title, question()), ('More', null));
    await app.select('form');
    expect(app.value(named('a'), visible()), 'y');
    server.on('POST /go', '', status: 204, headers: {'nav-open': 'sheet /more'});
    await app.perform(Element.parse(utf8.encode('<button post="/go"/>')), visible());
    expect((visible().title, question()), ('More', null));
  });

  test('nothing is asked if nothing was changed, or without a guard', () async {
    await openGuarded();
    app
      ..enter('y', named('a'), visible())
      ..enter('x', named('a'), visible());
    await closeSheet();
    expect(visible().title, 'Home');
    server.on('GET /edit', '<screen title="Edit"><form><text-field name="a"/></form></screen>');
    await tap('edit');
    app.enter('y', named('a'), visible());
    await closeSheet();
    expect(visible().title, 'Home');
  });

  test('the server closes a guarded form without a question', () async {
    await openGuarded();
    server.on('POST /save', '', status: 204, headers: {'nav-close': 'sheet'});
    app.enter('y', named('a'), visible());
    await tap('save');
    expect(visible().title, 'Home');
    expect(question(), isNull);
  });

  test('changes stay unsaved after an error, and not after a success', () async {
    await openGuarded();
    server.on('POST /save', '''
      <screen title="Edit"><form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="y" error="No"/></form>
      <button id="save" submit="f"/></screen>''', status: 422);
    app.enter('y', named('a'), visible());
    await tap('save');
    expect(named('a')['error'], 'No');
    await closeSheet();
    expect(question(), 'Discard changes?');
    visible().confirming = null;
    server.on('POST /save', '', status: 204);
    await tap('save');
    await closeSheet();
    expect(visible().title, 'Home');
  });

  /// A sheet with a guarded form, and controls that have the server close it.
  Future<void> openDraft() async {
    await start('<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>');
    server
      ..on(
        'GET /edit',
        '''
      <screen title="Edit"><button id="drop" delete="/draft" guard="sheet"/><button id="plain" delete="/draft"/>
      <button id="sure" delete="/draft" guard="sheet" confirm="Really?"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="x"/><button id="save" submit="" delete="/draft" guard="sheet"/></form></screen>''',
      )
      ..on(
        'GET /more',
        '<screen title="More"><button id="here" delete="/draft" guard="screen"/><button id="all" delete="/draft" guard="sheet"/></screen>',
      )
      ..on('DELETE /draft', '', status: 204, headers: {'nav-close': 'sheet'});
    await tap('edit');
  }

  test('a control with a guard asks before its request, and only once', () async {
    await openDraft();
    app.enter('y', named('a'), visible());
    final before = server.requests.length;
    await tap('drop');
    expect((question(), server.requests.length), ('Discard changes?', before));
    // The user stays, and then does not.
    visible().confirming = null;
    expect(app.value(named('a'), visible()), 'y');
    await tap('drop');
    await agree();
    expect((visible().title, question()), ('Home', null));
    expect(server.requests.skip(before), ['DELETE /draft']);
  });

  test('a control with a guard asks nothing if nothing was changed, or if it submits the form', () async {
    await openDraft();
    await tap('drop');
    expect((visible().title, question()), ('Home', null));
    for (final id in ['save', 'plain']) {
      await tap('edit');
      app.enter('y', named('a'), visible());
      await tap(id);
      expect((visible().title, question()), ('Home', null), reason: id);
    }
  });

  test('a control with a guard counts what it may close, and asks its own question instead', () async {
    await openDraft();
    app.enter('y', named('a'), visible());
    await tap('sure');
    expect(question(), 'Really?');
    visible().confirming = null;
    await tap('more');
    await tap('all');
    expect(question(), 'Discard changes?');
    visible().confirming = null;
    await tap('here');
    expect((visible().title, question()), ('Home', null));
  });

  test('changes stay guarded if the request after the question fails', () async {
    await openDraft();
    server.on('DELETE /draft', '', status: 500);
    app.enter('y', named('a'), visible());
    await tap('drop');
    await agree();
    expect((visible().title, app.value(named('a'), visible())), ('Edit', 'y'));
    visible().confirming = null;
    await closeSheet();
    expect(question(), 'Discard changes?');
  });

  // Suggestions with a request

  const address = '''
    <screen><form><text-field name="street" get="/find" target="this" swap="inner"/>
    <text-field id="city" name="city"/><text-field id="state" name="state"/><text-field name="note"/></form></screen>''';

  /// Types into the street, and then chooses the second suggestion.
  Future<void> chooseStreet() async {
    server
      ..on(
        'GET /find?street=ma',
        '<response><option value="Main St" label="Main St, Ames" get="/places/1"/><option value="Main St" label="Main St, Boise" get="/places/2"/></response>',
      )
      ..on(
        'GET /places/2',
        '<response><update target="#city" value="Boise"/><update target="#state" value="ID"/></response>',
      );
    app.enter('ma', named('street'), visible());
    await wait(20);
    app.choose((value: 'Main St', label: 'Main St, Boise'), named('street'), visible());
  }

  List<String> values(List<String> names) => [for (final name in names) app.value(named(name), visible())];

  test('a suggestion with a request shows its value at once, and its answer fills in other inputs', () async {
    await start(address);
    app
      ..enter('Old', named('city'), visible())
      ..enter('Ring twice', named('note'), visible());
    await chooseStreet();
    expect(values(['street', 'city']), ['Main St', 'Old']);
    await wait(20);
    expect(server.requests.skip(3), ['GET /places/2']);
    expect(values(['street', 'city', 'state', 'note']), ['Main St', 'Boise', 'ID', 'Ring twice']);
  });

  test('the answer to a suggestion keeps what was typed while it was on its way', () async {
    await start(address);
    server.during['GET /places/2'] = () async => app.enter('New', named('city'), visible());
    await chooseStreet();
    await wait(20);
    expect(values(['street', 'city', 'state']), ['Main St', 'New', 'ID']);
  });

  test('another suggestion takes the place of the last one, and sends nothing without a request', () async {
    await start('''
    <screen><form><text-field name="street"><option value="A" label="A" post="/a" include="form"/><option value="B" label="B"/></text-field>
    <text-field id="city" name="city"/></form></screen>''');
    server.on('POST /a', '<update target="#city" value="Ames"/>');
    server.during['POST /a'] = () async => app.choose((value: 'B', label: 'B'), named('street'), visible());
    app.choose((value: 'A', label: 'A'), named('street'), visible());
    await wait(40);
    expect(server.requests.skip(2), ['POST /a street=A&city=']);
    expect(values(['street', 'city']), ['B', '']);
  });

  test('an update with a value replaces what was typed, and any other keeps it', () async {
    await start(
      '<screen><button id="go" post="/go"/><text-field id="a" name="a"/><text-field id="b" name="b"/><text-field id="c" name="c"/></screen>',
    );
    server.on(
      'POST /go',
      '<response><update target="#a" value="10"/><update target="#b" error="No"/><update target="#c" value=""/></response>',
    );
    for (final name in ['a', 'b', 'c']) {
      app.enter('1', named(name), visible());
    }
    await tap('go');
    expect(values(['a', 'b', 'c']), ['10', '1', '']);
  });

  test('a multi-picker with a marker says that it was sent, also when nothing is chosen', () async {
    await start('''
    <screen><form id="f" post="/send"><multi-picker name="x" value="oat" marker="x-sent"/></form><button id="send" submit="f"/>
    <multi-picker name="y" value="a" marker="y-sent" post="/save"/></screen>''');
    await tap('send');
    app
      ..enter('', named('x'), visible())
      ..enter('', named('y'), visible());
    await wait(20);
    await tap('send');
    expect(server.requests.skip(2), [
      'POST /send x-sent=true&x=oat',
      'POST /save y-sent=true',
      'POST /send x-sent=true',
    ]);
  });
}
