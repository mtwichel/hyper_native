import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/control.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/swap.dart';

import 'fake_server.dart';

/// The same rules as HyperAppTests.swift and HyperAppTest.kt, in the same order.
void main() {
  late FakeServer server;
  late HyperApp app;

  HyperApp newApp({BearerToken? token}) => HyperApp(
    token: token,
    cache: ScreenCache(MemoryStorage()),
    home: Uri.parse('http://shop.test/'),
    transport: server,
    inputs: {'text-field': (_) => '', 'toggle': (_) => 'false', 'search': (_) => ''},
    catalogs: ['core/1'],
  );

  /// What happens when the system ends the app and the user returns.
  Future<void> restart() async {
    final saved = app.save();
    server.requests.clear();
    app = newApp();
    await app.start(restoring: saved);
  }

  setUp(() async {
    server = FakeServer()
      ..on('GET /', '''
        <app>
          <tab id="menu" title="Menu" icon="cup" href="/menu"/>
          <tab id="orders" title="Orders" icon="receipt" href="/orders"/>
        </app>''')
      ..on(
        'GET /menu',
        '''
        <screen title="Menu">
          <toolbar><button id="bag" get="/bag" open="sheet"/></toolbar>
          <item id="latte" get="/latte" open="push" loading-title="Latte"/>
        </screen>''',
        headers: {'cache-groups': '"menu"'},
      )
      ..on('GET /latte', '''
        <screen title="Caffè latte">
          <button id="bag" get="/bag" open="sheet"/>
          <button id="heart" post="/latte/heart" target="this"/>
        </screen>''')
      ..on('GET /bag', '''
        <screen title="Bag">
          <form id="checkout" post="/orders"><text-field name="name" value=""/></form>
          <button id="done" submit="checkout"/>
          <item id="milk" get="/milk" open="push"/>
        </screen>''')
      ..on('GET /milk', '<screen title="Milk"/>')
      ..on('GET /orders', '<screen title="Orders"/>', headers: {'cache-groups': '"orders"'})
      ..on('GET /orders/7', '<screen title="Order 7"/>');
    app = newApp();
    await app.start();
  });

  Element find(Screen screen, String id) => screen.content!.first((each) => each.id == id)!;
  Element field(Screen screen) => screen.content!.first((each) => each.tag == 'text-field')!;
  Future<void> tap(String id) => app.tap(find(app.visibleScreen!, id), app.visibleScreen!);
  List<String> titles() => [
    for (final layer in app.tabs[0].layer.stack)
      for (final screen in layer.screens) screen.title,
  ];

  test('only the visible tab loads', () async {
    expect(server.requests, ['GET /', 'GET /menu']);
    await app.select('orders');
    expect(server.requests.last, 'GET /orders');
  });

  test('only the first of two tabs with one id is shown', () async {
    server.on('GET /', '''
      <app>
        <tab id="menu" title="Menu" href="/menu"/>
        <tab id="menu" title="Again" href="/orders"/>
        <tab id="orders" title="Orders" href="/orders"/>
      </app>''');
    app = newApp();
    await app.start();
    expect([for (final tab in app.tabs) tab.id], ['menu', 'orders']);
    expect(app.tabs[0].element['title'], 'Menu');
    expect(app.visibleScreen!.title, 'Menu');
  });

  test('push, and sheet, and push inside the sheet', () async {
    await tap('latte');
    await tap('bag');
    await tap('milk');
    expect(titles(), ['Menu', 'Caffè latte', 'Bag', 'Milk']);
    expect(app.tabs[0].layer.path, hasLength(1));
    expect(app.tabs[0].layer.presented?.path, hasLength(1));
  });

  test('one response closes the sheet, switches tab and pushes', () async {
    server.on(
      'POST /orders',
      '''
      <response>
        <update target="#bag" badge=""/>
        <response><update target="#tab-orders" badge="1"/></response>
      </response>''',
      headers: {'nav-close': 'sheet', 'nav-tab': 'orders', 'nav-open': 'push /orders/7'},
    );
    await tap('bag');
    final sheet = app.visibleScreen!;
    app.enter('Zoë & co', field(sheet), sheet);
    await tap('done');

    expect(server.requests, contains('POST /orders name=Zo%C3%AB+%26+co'));
    expect(titles(), ['Menu']);
    expect(app.selectedTab, 'orders');
    expect(app.visibleScreen?.title, 'Order 7');
    expect(app.tabs[1].element['badge'], '1');
  });

  test('updates reach every live screen', () async {
    server.on(
      'POST /latte/heart',
      '<response><button id="heart"/><update target="#bag" badge="2"/></response>',
    );
    await tap('latte');
    await tap('heart');
    final screens = app.tabs[0].layer.screens;
    expect([for (final screen in screens) find(screen, 'bag')['badge']], ['2', '2']);
    expect(find(screens[1], 'heart').request, isNull);
  });

  test('a stale screen reloads when the user returns to it', () async {
    server.on('POST /latte/heart', '', status: 204, headers: {'cache-group-invalidation': '"menu", "x"'});
    await tap('latte');
    await tap('heart');
    expect(server.requests.where((each) => each == 'GET /menu'), hasLength(1));
    await app.setPath([], app.tabs[0].layer);
    expect(server.requests.where((each) => each == 'GET /menu'), hasLength(2));
  });

  /// A change to the orders, made on the menu.
  Future<void> changeOrders() =>
      app.perform(Element.parse(utf8.encode('<button post="/x"/>')), app.tabs[0].layer.root);

  test('a change counts for a screen that was still loading', () async {
    server.on('POST /x', '', status: 204, headers: {'cache-group-invalidation': '"orders"'});
    server.during['GET /orders'] = () async {
      await app.select('menu');
      await changeOrders();
    };
    await app.select('orders');
    expect(server.requests, ['GET /', 'GET /menu', 'GET /orders', 'POST /x']);
    await app.select('orders');
    await app.select('orders');
    expect(server.requests.where((each) => each == 'GET /orders'), hasLength(2));
  });

  test('a visible screen loads again if it changed on the way', () async {
    server.on('POST /x', '', status: 204, headers: {'cache-group-invalidation': '"orders"'});
    server.during['GET /orders'] = changeOrders;
    await app.select('orders');
    expect(server.requests, ['GET /', 'GET /menu', 'GET /orders', 'POST /x', 'GET /orders']);
  });

  test('coming back after a while reloads what the user sees', () async {
    await tap('latte');
    await app.comeBack(after: const Duration(seconds: 59));
    expect(server.requests, ['GET /', 'GET /menu', 'GET /latte']);
    await app.comeBack(after: const Duration(seconds: 60));
    expect(server.requests, ['GET /', 'GET /menu', 'GET /latte', 'GET /latte']);
    await app.setPath([], app.tabs[0].layer);
    await app.setPath([], app.tabs[0].layer);
    expect(server.requests, ['GET /', 'GET /menu', 'GET /latte', 'GET /latte', 'GET /menu']);
  });

  test("a failed form shows the server's markup in place", () async {
    server.on(
      'POST /orders',
      '<screen title="Fix it"><text-field name="name" value="echo"/></screen>',
      status: 422,
    );
    await tap('bag');
    final sheet = app.visibleScreen!;
    app.enter('typed', field(sheet), sheet);
    await tap('done');
    expect(app.visibleScreen, same(sheet));
    expect(sheet.title, 'Fix it');
    expect(app.value(field(sheet), sheet), 'echo');
  });

  test('a refresh keeps what the user typed', () async {
    await tap('bag');
    final sheet = app.visibleScreen!;
    app.enter('typed', field(sheet), sheet);
    await app.load(sheet);
    expect(app.value(field(sheet), sheet), 'typed');
  });

  const savingForm = '''
    <screen title="Bag"><form id="f" post="/orders">
      <toggle name="offers" value="true" post="/settings"/>
      <text-field name="name"><fallback><text-field name="name" value="old"/></fallback></text-field>
    </form><button id="done" submit="f"/></screen>''';

  test('a refresh shows what the server has for an input that saves itself', () async {
    server
      ..on('GET /bag', savingForm)
      ..on('POST /settings', '', status: 500);
    await tap('bag');
    final sheet = app.visibleScreen!;
    Element input(String name) => sheet.content!.first((each) => each['name'] == name)!;
    app.enter('false', input('offers'), sheet);
    app.enter('typed', input('name'), sheet);
    expect(app.value(input('offers'), sheet), 'false');
    while (sheet.errorMessage == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await app.load(sheet);
    expect(app.value(input('offers'), sheet), 'true');
    expect(app.value(input('name'), sheet), 'typed');
  });

  test('the fallback of a known input is not sent', () async {
    server.on('GET /bag', savingForm);
    await tap('bag');
    await tap('done');
    expect(server.requests.last, 'POST /orders offers=true&name=');
  });

  test('closing from a screen that is gone does nothing', () async {
    server.on('POST /latte/heart', '', status: 204, headers: {'nav-close': 'screen'});
    await tap('latte');
    final gone = app.visibleScreen!;
    await app.setPath([], app.tabs[0].layer);
    await app.perform(find(gone, 'heart'), gone);
    expect(titles(), ['Menu']);
  });

  test('other servers are refused', () async {
    final screen = app.visibleScreen!;
    for (final address in [
      'https://evil.test/',
      '//evil.test/',
      'http://shop.test:81/',
      'file:///etc/hosts',
    ]) {
      await app.perform(Element.parse(utf8.encode('<item get="$address"/>')), screen);
    }
    expect(server.requests, ['GET /', 'GET /menu']);
    expect(titles(), ['Menu']);
  });

  test('a screen that fails to load says so', () async {
    server.on('GET /latte', '', status: 500);
    await tap('latte');
    expect(app.visibleScreen?.phase, Phase.failed);
    expect(app.visibleScreen?.title, 'Latte');
  });

  test('a rejected token is replaced once', () async {
    final asked = <bool>[];
    app = newApp(
      token: (isRejected) {
        asked.add(isRejected);
        return isRejected ? 'new' : 'old';
      },
    );
    server.accepts = (token) => token == 'Bearer new';
    await app.start();
    expect(server.tokens.skip(server.tokens.length - 4), [
      'Bearer old',
      'Bearer new',
      'Bearer old',
      'Bearer new',
    ]);
    expect(asked, [false, true, false, true]);
    expect(app.visibleScreen?.title, 'Menu');
  });

  test('a 401 leads to signing in, whatever was asked for', () async {
    server
      ..on('GET /sign-in', '<screen title="Sign in"><button id="in" post="/sign-in"/></screen>')
      ..on('POST /sign-in', '<app><tab id="menu" title="Menu" icon="cup" href="/menu"/></app>');
    await tap('latte');
    final old = app.visibleScreen!;
    server.accepts = (_) => false;
    await app.load(old);
    expect(app.tabs, isEmpty);
    expect(app.visibleScreen?.title, 'Sign in');
    // One that was still on its way.
    final signIn = app.visibleScreen;
    await app.load(old);
    expect(app.visibleScreen, same(signIn));
    server.accepts = null;
    await tap('in');
    expect(titles(), ['Menu']);
  });

  test('nothing is restored for someone who is signed out', () async {
    server.on('GET /sign-in', '<screen title="Sign in"/>');
    await tap('latte');
    server.accepts = (_) => false;
    await restart();
    expect(app.single?.screens.map((screen) => screen.title), ['Sign in']);
  });

  test('restores stacks, sheets and input', () async {
    await tap('latte');
    await tap('bag');
    final sheet = app.visibleScreen!;
    const typed = 'Zoë <"&"> \'x\'\n\t2';
    app.enter(typed, field(sheet), sheet);
    await tap('milk');
    await restart();

    expect(server.requests, ['GET /', 'GET /milk'], reason: 'only what is visible loads');
    expect(titles(), ['Menu', 'Caffè latte', 'Bag', 'Milk']);
    // A second time, before the form has loaded.
    await restart();
    final layer = app.tabs[0].layer.presented!;
    await app.setPath([], layer);
    expect(app.value(field(layer.root), layer.root), typed);
  });

  test('restores input the server echoed, but not passwords or sent settings', () async {
    String form(String name) =>
        '''
      <screen title="Bag"><form id="checkout" post="/orders">
        <text-field name="name" value="$name"/><text-field name="secret" kind="password"/>
        <toggle name="offers" value="true" post="/settings"/>
      </form><button id="done" submit="checkout"/></screen>''';
    server
      ..on('GET /bag', form(''))
      ..on('POST /orders', form('Zoe'), status: 422)
      ..on('POST /settings', '', status: 204);
    await tap('bag');
    await tap('done');
    Element named(String name) => app.visibleScreen!.content!.first((each) => each['name'] == name)!;
    app.enter('hunter2', named('secret'), app.visibleScreen!);
    app.enter('false', named('offers'), app.visibleScreen!);
    expect(app.save(), isNot(contains('hunter2')));
    await restart();
    expect(
      [
        for (final name in ['name', 'secret', 'offers']) app.value(named(name), app.visibleScreen!),
      ],
      ['Zoe', '', 'true'],
    );
  });

  test('restores a search with its results', () async {
    server
      ..on(
        'GET /menu',
        '<screen title="Menu"><search name="q" get="/find" target="#r"/><list id="r"/></screen>',
      )
      ..on('GET /find?q=mat', '<list id="r"><item id="matcha"/></list>');
    final menu = app.visibleScreen!;
    await app.load(menu);
    app.enter('mat', menu.content!.first((each) => each.tag == 'search')!, menu);
    await restart();
    expect(find(app.visibleScreen!, 'r').children.single.id, 'matcha');
  });

  test('restoring survives a changed server and bad data', () async {
    await app.select('orders');
    await restart();
    expect(app.selectedTab, 'orders');
    server.on('GET /', '<app><tab id="menu" title="Menu" href="/menu"/></app>');
    await restart();
    expect(app.selectedTab, 'menu');

    const evil = '{"tab":"menu","layers":[{"tab":"menu","screens":[{},{"url":"https://evil.test/"}]}]}';
    for (final bad in ['', '{', '{}', '[1]', '{"tab":1,"layers":[2]}', evil]) {
      app = newApp();
      await app.start(restoring: bad);
      expect(titles(), ['Menu']);
    }
  });

  test('a restore waits for the server', () async {
    await tap('latte');
    final saved = app.save();
    server.on('GET /', '', status: 503);
    app = newApp();
    await app.start(restoring: saved);
    expect(app.save(), saved);
    server.on('GET /', '<app><tab id="menu" title="Menu" href="/menu"/></app>');
    await app.start();
    expect(titles(), ['Menu', 'Caffè latte']);
  });

  test('a redirect gives the screen its last address', () async {
    const next = '<button id="next" get="next"/>';
    server.on('GET /latte', '<screen title="Moved">$next</screen>', headers: {'x-url': '/drinks/latte'});
    server.on('GET /drinks/latte', '<screen title="Latte">$next</screen>');
    await tap('latte');
    await app.load(app.visibleScreen!);
    expect(server.requests.sublist(server.requests.length - 2), ['GET /latte', 'GET /drinks/latte']);
    await tap('next');
    expect(server.requests.last, 'GET /drinks/next');
  });

  test('swap styles', () {
    String outline(Element element) => element.children.isEmpty
        ? '<${element.tag}/>'
        : '<${element.tag}>${element.children.map(outline).join()}</${element.tag}>';
    const expected = {
      SwapStyle.outer: '<x/>|<c/>',
      SwapStyle.inner: '<b><x/></b>|<c/>',
      SwapStyle.append: '<b><a/><x/></b>|<c/>',
      SwapStyle.prepend: '<b><x/><a/></b>|<c/>',
      SwapStyle.before: '<x/>|<b><a/></b>|<c/>',
      SwapStyle.after: '<b><a/></b>|<x/>|<c/>',
      SwapStyle.delete: '<c/>',
      SwapStyle.none: '<b><a/></b>|<c/>',
    };
    for (final MapEntry(key: style, value: result) in expected.entries) {
      final tree = Element.parse(utf8.encode('<root><b id="b"><a/></b><c/></root>'));
      final swapped = tree.swap(parseTarget('#b', on: tree)!, style, [Element.parse(utf8.encode('<x/>'))])!;
      expect(swapped.children.map(outline).join('|'), result, reason: style.name);
    }
  });
}
