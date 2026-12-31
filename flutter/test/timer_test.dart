import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/control.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/timers.dart';
import 'package:hyper_native/src/ui/due_controls.dart';
import 'package:hyper_native/src/ui/registry.dart' show HyperScope;
import 'package:hyper_native/src/ui/screen_view.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same tests as TimerTests.swift.
void main() {
  late FakeServer server;
  late HyperApp app;
  late DateTime time;

  setUp(() async {
    time = DateTime(2027);
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on(
        'GET /home',
        '<screen title="Home"><text id="t" post="/late" trigger="after 20s">Soon</text></screen>',
      )
      ..on('GET /other', '<screen title="Other"/>')
      ..on('POST /late', '')
      ..on(
        'POST /new',
        '<update target="#t"><text id="t" post="/late" trigger="after 20s">New</text></update>',
      )
      ..on('POST /gone', '<update target="#t" swap="delete"/>');
    app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {},
      catalogs: ['core/1'],
      isKnown: (tag) => tag == 'known',
      cache: ScreenCache(MemoryStorage(), now: () => time),
    );
    await app.start();
  });

  Screen screen() => app.visibleScreen!;
  Element parse(String xml) => Element.parse(utf8.encode(xml));
  Future<void> perform(String xml) => app.perform(parse(xml), screen());
  Future<void> due() => app.runDue(screen());
  void later(int seconds) => time = time.add(Duration(seconds: seconds));
  List<String> posts() => [
    for (final request in server.requests)
      if (request.startsWith('POST')) request,
  ];

  test('it fires once, that long after it arrived', () async {
    expect(app.untilDue(screen()), const Duration(seconds: 20));
    later(19);
    await due();
    expect(posts(), isEmpty);
    expect(app.untilDue(screen()), const Duration(seconds: 1));
    later(1);
    await due();
    await due();
    expect(posts(), ['POST /late']);
    expect(app.untilDue(screen()), null);
  });

  test('a new element with the same id starts again', () async {
    later(15);
    await perform('<button post="/new"/>');
    later(15);
    await due();
    expect(posts(), ['POST /new']);
    later(5);
    await due();
    expect(posts(), ['POST /new', 'POST /late']);
  });

  test('one that has gone does nothing', () async {
    await perform('<button post="/gone"/>');
    expect(app.untilDue(screen()), null);
    later(30);
    await due();
    expect(posts(), ['POST /gone']);
  });

  test('one on a closed screen does nothing, and one under another screen waits', () async {
    final home = screen();
    await perform('<button get="/other"/>');
    later(30);
    expect(app.untilDue(home), null);
    await app.runDue(home);
    expect(posts(), isEmpty);
    await app.back();
    expect(app.untilDue(home), Duration.zero);
    await due();
    expect(posts(), ['POST /late']);

    server.on('GET /other', '<screen title="Other"><text post="/late" trigger="after 20s"/></screen>');
    await perform('<button get="/other"/>');
    final other = screen();
    await app.back();
    later(30);
    await app.runDue(other);
    expect(posts().length, 1);
  });

  test('a fallback counts only where it is drawn', () async {
    server.on(
      'GET /other',
      '<screen><known><fallback><text post="/a" trigger="after 5s"/></fallback></known>'
          '<odd><fallback><text post="/b" trigger="after 5s"/></fallback></odd></screen>',
    );
    await perform('<button get="/other"/>');
    later(5);
    await due();
    expect(posts(), ['POST /b']);
  });

  test('the words of the trigger', () {
    Element element(String trigger) => parse('<text get="/a" trigger="$trigger"/>');
    expect((element('after 20s').trigger! as AfterTrigger).delay, const Duration(seconds: 20));
    expect(element('after 1.5s').isTappable, false);
    for (final odd in ['after', 'after 20', 'after 0.1s', 'after -5s']) {
      expect(element(odd).trigger, null);
    }
  });

  testWidgets('its screen runs it, and not in the background', (tester) async {
    Future<void> pass(int seconds) async {
      later(seconds);
      await tester.pump(Duration(seconds: seconds));
    }

    await tester.pumpWidget(DueControls(app, screen(), child: const SizedBox()));
    await pass(19);
    expect(posts(), isEmpty);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await pass(100);
    expect(posts(), isEmpty);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pass(1);
    expect(posts(), ['POST /late']);
    await pass(100);
    expect(posts().length, 1);
  });

  test('a countdown sends its request once at zero', () async {
    server
      ..on('GET /other', '<screen><countdown id="c" seconds="90" post="/late"/></screen>')
      ..on('POST /more', '<update target="#c" seconds="120"/>');
    await perform('<button get="/other"/>');
    final countdown = screen().content!.first((element) => element.tag == 'countdown')!;
    int left() => TimeLeft(screen().timers[countdown.uid]!.at.difference(time)).seconds;
    expect(countdown.isTappable, false);
    later(60);
    expect(left(), 30);
    // More time from the server.
    await perform('<button post="/more"/>');
    later(119);
    await due();
    expect(posts(), ['POST /more']);
    // Also if the app was away far longer.
    later(5000);
    expect(left(), 0);
    await due();
    await due();
    expect(posts(), ['POST /more', 'POST /late']);
  });

  test('the words of a countdown', () {
    final times = [
      for (final time in [-3000, 0, 400, 1000, 59200, 90000, 3723000]) TimeLeft(Duration(milliseconds: time)),
    ];
    expect(
      [for (final time in times) time.clock],
      ['0:00', '0:00', '0:01', '0:01', '1:00', '1:30', '1:02:03'],
    );
    expect(
      [for (final time in times) time.spoken],
      [
        ...['0 seconds', '0 seconds', '1 second', '1 second', '1 minute', '1 minute 30 seconds'],
        '1 hour 2 minutes',
      ],
    );
    for (final odd in ['', 'soon', '-1', 'NaN']) {
      expect(parse('<countdown seconds="$odd"/>').delay, null);
    }
  });

  testWidgets('a countdown shows the time, right again after a while away', (tester) async {
    final semantics = tester.ensureSemantics();
    server.on(
      'GET /other',
      '<screen><column><countdown seconds="90" label="Booked for" post="/late"/>'
          '<countdown seconds="30" total="60" style="bar" tone="danger"/></column></screen>',
    );
    await perform('<button get="/other"/>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperScope(
          app: app,
          registry: Registry(),
          child: Material(child: ScreenView(screen(), app.baseLayer!)),
        ),
      ),
    );
    double? bar() => tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value;
    expect(find.text('1:30'), findsOne);
    expect(bar(), 0.5);
    later(1);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:29'), findsOne);
    expect(find.bySemanticsLabel('Booked for: 1 minute 29 seconds'), findsOne);
    // Its timers stood still, but time did not.
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    later(79);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('0:10'), findsOne);
    expect(bar(), 0);
    later(10);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('0:00'), findsOne);
    expect(posts(), ['POST /late']);
    semantics.dispose();
  });
}
