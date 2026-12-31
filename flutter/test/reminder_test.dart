import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart' show HyperView, Registry;
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/reminder.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'device_test.dart' show HeaderLog;
import 'fake_server.dart';

/// Keeps what the system would.
class FakeReminders implements ReminderCenter {
  var permission = ReminderPermission.granted;
  int asked = 0;
  final reminders = <Reminder>[];

  @override
  Future<ReminderPermission> allow() async {
    asked++;
    return permission;
  }

  @override
  Future<void> set(Reminder reminder) async {
    await remove(reminder.id);
    reminders.add(reminder);
  }

  @override
  Future<void> remove(String id) async => reminders.removeWhere((each) => each.id == id);
  @override
  Future<void> removeAll() async => reminders.clear();
}

/// The same tests as ReminderTests.swift.
void main() {
  late HeaderLog server;
  late FakeReminders center;
  late MemoryStorage storage;
  late HyperApp app;
  final now = DateTime.parse('2027-05-03T12:00:00Z');

  Future<void> start({bool canRemind = true}) async {
    app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {},
      catalogs: ['core/1'],
      cache: ScreenCache(storage, now: () => now),
      reminders: canRemind ? center : null,
    );
    await app.start();
  }

  setUp(() {
    server = HeaderLog()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home"/>')
      ..on('GET /other', '<screen title="Other"/>')
      ..on('POST /remind', '');
    center = FakeReminders();
    storage = MemoryStorage();
  });

  Future<void> perform(String xml) => app.perform(Element.parse(utf8.encode(xml)), app.visibleScreen!);
  Future<void> remind({
    String id = 'match-7',
    String at = '2027-05-03T18:40:00.000Z',
    String title = 'Kick-off',
  }) => perform(
    '<button post="/remind" remind="$id" remind-at="$at" remind-title="$title" '
    'remind-message="Soon" remind-open="/matches/7"/>',
  );
  String? sent() => server.headers.last['Hyper-Reminder'];

  test('a control sets a reminder, and the server hears', () async {
    await start();
    expect(center.asked, 0);
    await remind();
    expect(sent(), 'granted');
    final Reminder(:id, :at, :title, :message, :link) = center.reminders.single;
    expect([id, title, message, link], ['match-7', 'Kick-off', 'Soon', 'http://shop.test/matches/7']);
    expect(at.difference(now), const Duration(hours: 6, minutes: 40));
    expect(app.visibleScreen!.busy, isEmpty);
  });

  test('the same id replaces, and another control removes', () async {
    await start();
    await remind();
    await remind(title: 'Later');
    await remind(id: 'match-8', at: '2027-05-03T20:40:00+02:00');
    expect([for (final each in center.reminders) each.title], ['Later', 'Kick-off']);
    await perform('<button post="/remind" forget="match-7"/>');
    expect(sent(), null);
    expect([for (final each in center.reminders) each.id], ['match-8']);
  });

  test('the server hears that the user refused', () async {
    await start();
    center.permission = ReminderPermission.denied;
    await remind();
    expect(sent(), 'denied');
    expect(center.reminders, isEmpty);
  });

  test('what makes no sense is unavailable, and asks nothing', () async {
    await start();
    for (final at in ['2027-05-03T11:59:59Z', '2027-05-03T18:40:00', 'tomorrow', '']) {
      await remind(at: at);
      expect(sent(), 'unavailable');
    }
    await remind(title: '');
    expect(sent(), 'unavailable');
    expect(center.asked, 0);
    expect(center.reminders, isEmpty);
  });

  test('an app without reminders says so', () async {
    await start();
    expect(server.headers.every((each) => each['Hyper-Client']!.endsWith('; reminders')), true);
    await start(canRemind: false);
    await remind();
    expect(server.headers.last['Hyper-Client'], isNot(contains('reminders')));
    expect(sent(), 'unavailable');
  });

  test('nothing is set if the server refuses', () async {
    await start();
    server.on('POST /remind', '', status: 409, headers: {'nav-message': 'Full'});
    await remind();
    expect(sent(), 'granted');
    expect(center.reminders, isEmpty);
    center.reminders.add(Reminder(id: 'a', at: now, title: 'A'));
    await perform('<button post="/remind" forget="a"/>');
    expect(center.reminders.length, 1);
  });

  test('only the user sets one', () async {
    await start();
    final count = server.requests.length;
    const reminder = 'remind="a" remind-at="2028-01-01T00:00:00Z" remind-title="A"';
    for (final trigger in ['appear', 'every 5s', 'after 5s']) {
      await perform('<text post="/remind" trigger="$trigger" $reminder/>');
    }
    await perform('<button get="/other" $reminder/>');
    expect(center.asked, 0);
    expect(server.requests.length, count);
  });

  test('signing out removes all', () async {
    await start();
    await remind();
    server.on('POST /sign-out', '<app href="/other"/>');
    await perform('<button post="/sign-out"/>');
    expect(app.visibleScreen!.title, 'Other');
    expect(center.reminders, isEmpty);
  });

  test('a 401 at the start removes all', () async {
    await start();
    await remind();
    await start();
    expect(center.reminders.length, 1);
    server.on('GET /', '<app href="/other"/>', status: 401);
    await start();
    expect(center.reminders, isEmpty);
  });

  test('none is set for someone who has signed out meanwhile', () async {
    await start();
    server.on('POST /sign-out', '<app href="/other"/>');
    server.during['POST /remind'] = () => perform('<button post="/sign-out"/>');
    await remind();
    expect(server.requests, contains('POST /sign-out'));
    expect(center.reminders, isEmpty);
  });

  testWidgets('the plugin sets it, and hands over a tap', (tester) async {
    const channel = MethodChannel('dev.hypernative/reminders');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add('${call.method} ${(call.arguments as Map?)?['id'] ?? ''}'.trim());
      return switch (call.method) {
        // The tap that started the app.
        'listen' => 'http://shop.test/other',
        'allow' => 'granted',
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    server
      ..on(
        'GET /other',
        '<screen title="Other"><button label="Remind me" post="/remind" remind="a" '
            'remind-at="2199-01-01T00:00:00Z" remind-title="A"/></screen>',
      )
      ..on('GET /matches/7', '<screen title="Match"/>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(),
          transport: server,
          reminders: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Other'), findsOne);
    await tester.tap(find.text('Remind me'));
    await tester.pumpAndSettle();
    expect(calls, ['listen', 'allow', 'set a']);
    // One while the app runs.
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('open', 'http://shop.test/matches/7')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Match'), findsOne);
  });
}
