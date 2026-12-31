import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same rules as disabled.test.ts, DisabledTests.swift and DisabledTest.kt.
void main() {
  late FakeServer server;
  late HyperApp app;
  setUp(
    () => server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('POST /do', '', status: 204),
  );

  /// An app with one screen.
  Future<void> start(String content) async {
    server.on('GET /home', '<screen>$content</screen>');
    app = HyperApp(
      cache: ScreenCache(MemoryStorage()),
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: Registry().inputs,
      catalogs: ['core/1'],
    );
    await app.start();
    server.requests.clear();
  }

  Screen visible() => app.visibleScreen!;
  Element element(String id) => visible().content!.first((each) => each.id == id)!;
  Future<void> wait(int time) => Future<void>.delayed(Duration(milliseconds: time));

  test('a disabled control does nothing, however it would run', () async {
    await start(
      '''
      <button id="tap" post="/do" disabled="true" confirm="Sure?"/><link id="share" share="x" disabled="true"/>
      <text id="appear" post="/do" trigger="appear" disabled="true"/><text id="poll" post="/do" trigger="every 5s" disabled="true"/>
      <text-field id="input" name="n" value="a" put="/do" disabled="true"/>
      <text-field id="search" name="c" value="b" disabled="true"><option value="x" label="X" post="/do"/></text-field>''',
    );
    await app.tap(element('tap'), visible());
    expect(visible().confirming, isNull);
    await app.perform(element('tap'), visible());
    await app.perform(element('share'), visible());
    await app.appear(element('appear'), visible());
    await app.poll(element('poll'), visible());
    app
      ..enter('z', element('input'), visible())
      ..choose((value: 'x', label: 'X'), element('search'), visible());
    await wait(20);
    expect(app.value(element('input'), visible()), 'a');
    expect(app.value(element('search'), visible()), 'b');
    expect(server.requests, isEmpty);
  });

  test('a form is not sent through a disabled button, or while it is disabled itself', () async {
    await start(
      '''
      <form id="f" post="/do"><text-field id="n" name="n"/><button id="off" submit="true" disabled="true"/></form>
      <form id="g" post="/do" trigger="change" disabled="true"><text-field id="m" name="m"/><button id="on" submit="true"/></form>''',
    );
    await app.tap(element('off'), visible());
    await app.tap(element('on'), visible());
    app.enter('z', element('m'), visible());
    await wait(20);
    expect(server.requests, isEmpty);
  });

  test('the value of a disabled input is not sent, and a hidden one can stand in', () async {
    await start('''
      <form id="f" post="/do"><text-field name="a" value="1" disabled="true"/><hidden name="a" value="2"/>
      <hidden name="b" value="3" disabled="true"/><multi-picker name="c" marker="d" disabled="true"/><toggle name="e"/>
      <button id="go" submit="true"/></form>''');
    await app.tap(element('go'), visible());
    expect(server.requests, ['POST /do a=2&e=false']);
  });

  test('an update turns a control off and on, also while its change or its question waits', () async {
    await start('''
      <text-field id="n" name="n" put="/do"/><button id="ask" post="/do" confirm="Sure?"/>
      <text id="late" post="/do" trigger="appear" disabled="true"/><button id="flip" post="/flip"/>''');
    server.on(
      'POST /flip',
      '<response><update target="#n" disabled="true"/><update target="#ask" disabled="true"/><update target="#late" disabled="false"/></response>',
    );
    await app.appear(element('late'), visible());
    app.enter('z', element('n'), visible(), delay: const Duration(milliseconds: 50));
    await app.tap(element('ask'), visible());
    final question = visible().confirming!;
    await app.tap(element('flip'), visible());
    await app.perform(question, visible());
    await wait(80);
    expect(server.requests, ['POST /flip']);
    await app.appear(element('late'), visible());
    expect(server.requests, ['POST /flip', 'POST /do']);
  });

  testWidgets('whatever is disabled says so, and takes no tap, also a component of the app\'s own', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    server.on('GET /home', '''
      <screen><card post="/do" disabled="true"><text>Card</text></card><person post="/do" disabled="true"/>
      <card post="/do" disabled="true"><text>Outer</text><button label="Inside" post="/do"/></card>
      <chip post="/do" disabled="true">Chip</chip><menu label="More" disabled="true"/>
      <toggle name="t" label="Toggle" disabled="true"/><text-field name="f" label="Field" disabled="true"/>
      <stars name="d" label="Stars" disabled="true"/></screen>''');
    bool? knows;
    final registry = Registry(catalog: 'test/1')
      ..component('person', (context, node) {
        knows = node.isDisabled;
        return const Text('Zoe');
      })
      ..input(
        'stars',
        (context, node) => TextButton(onPressed: () => node.value = '5', child: const Text('Five')),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
    server.requests.clear();
    expect(knows, isTrue);
    for (final label in ['Card', 'Zoe', 'Outer', 'Chip', 'Toggle', 'Field', 'Stars']) {
      final data = tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
      expect(data.flagsCollection.isEnabled, Tristate.isFalse, reason: label);
      expect(data.hasAction(SemanticsAction.tap), isFalse, reason: label);
    }
    for (final label in ['Card', 'Zoe', 'Outer', 'Chip', 'Toggle', 'Field', 'Five']) {
      await tester.tap(find.text(label), warnIfMissed: false);
    }
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(server.requests, isEmpty);
    await tester.tap(find.text('Inside'));
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /do']);
    semantics.dispose();
  });
}
