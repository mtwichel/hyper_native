import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/location.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/ui/external.dart';

import 'device_test.dart' show HeaderLog;
import 'fake_server.dart';

/// The same tests as LocationTests.swift.
void main() {
  late HeaderLog server;
  late HyperApp app;
  late Location answer;

  /// Whether each question was for the exact place.
  late List<bool> asked;
  late Future<void> Function() during;

  setUp(() async {
    server = HeaderLog()
      ..on('GET /', '<app href="/home"/>')
      ..on(
        'GET /home',
        '<screen title="Home"><form id="f"><text-field name="q" value="tea"/></form>'
            '<text id="shops" get="/shops" ask="location" trigger="appear" target="this"/></screen>',
      )
      ..on('GET /other', '<screen title="Other"/>')
      ..on('POST /near', '')
      ..on('GET /shops', '<text>Here</text>');
    answer = const GrantedLocation(52.3702157, 4.8951679, 12.4);
    asked = [];
    during = () async {};
    app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {'text-field': (_) => ''},
      catalogs: ['core/1'],
      cache: ScreenCache(MemoryStorage()),
      locate: ({required isPrecise}) async {
        asked.add(isPrecise);
        await during();
        return answer;
      },
    );
    await app.start();
  });

  Future<void> perform(String xml) => app.perform(Element.parse(utf8.encode(xml)), app.visibleScreen!);
  String? sent() => server.headers.last['Hyper-Location'];

  test('the place goes along in a header, to about a kilometer', () async {
    during = () async => expect(app.visibleScreen!.busy.length, 1);
    await perform('<button post="/near" ask="location" submit="f"/>');
    expect(asked, [false]);
    expect(sent(), 'granted; latitude=52.37; longitude=4.90; accuracy=812');
    // Not in the address or the form.
    expect(server.requests.last, 'POST /near q=tea');
    expect(app.visibleScreen!.busy, isEmpty);
    // Only that request has it.
    await perform('<button post="/near"/>');
    expect(sent(), null);
  });

  test('an app can ask for the exact place', () async {
    await perform('<button get="/shops" target="#shops" ask="precise-location"/>');
    expect(asked, [true]);
    expect(sent(), 'granted; latitude=52.370216; longitude=4.895168; accuracy=12');
    expect(server.requests.last, 'GET /shops');
  });

  test("the server hears that the user refused, or that the device can't tell", () async {
    for (final (why, text) in const [
      (NoLocation.denied(), 'denied'),
      (NoLocation.unavailable(), 'unavailable'),
    ]) {
      answer = why;
      await perform('<button post="/near" ask="location"/>');
      expect(sent(), text);
    }
  });

  test('nothing asks but what the user does', () async {
    final count = server.requests.length;
    final screen = app.visibleScreen!;
    await app.perform(screen.content!.first((element) => element.id == 'shops')!, screen);
    for (final trigger in ['appear', 'every 5s', 'after 5s']) {
      await perform('<text post="/near" ask="location" trigger="$trigger"/>');
    }
    // The position would have to be in the address of the screen.
    await perform('<button get="/other" ask="location"/>');
    expect(asked, isEmpty);
    expect(server.requests.length, count);
  });

  test('nothing is sent once the screen has closed', () async {
    await perform('<button get="/other"/>');
    during = () => app.back();
    await perform('<button post="/near" ask="location"/>');
    expect(asked, [false]);
    expect(server.requests, isNot(contains('POST /near')));
  });

  testWidgets('what the plugin says', (tester) async {
    const system = MethodChannel('dev.hypernative/system');
    final messenger = tester.binding.defaultBinaryMessenger;
    Future<String> header(Future<Object?> Function(MethodCall call) plugin) async {
      messenger.setMockMethodCallHandler(system, plugin);
      return (await locateUser(isPrecise: true)).header(isPrecise: true);
    }

    expect(
      await header((call) async {
        expect(call.method, 'locate');
        expect(call.arguments, {'isPrecise': true});
        return {'latitude': 1.5, 'longitude': -2.25, 'accuracy': 30.0};
      }),
      'granted; latitude=1.500000; longitude=-2.250000; accuracy=30',
    );
    expect(await header((_) async => 'denied'), 'denied');
    expect(await header((_) async => 'unavailable'), 'unavailable');
    expect(await header((_) async => throw PlatformException(code: 'missing')), 'unavailable');
    // Such as on a desktop.
    expect(await header((_) async => throw MissingPluginException()), 'unavailable');
  });
}
