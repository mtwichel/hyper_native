import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/device.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/transport.dart';

import 'fake_server.dart';

/// Remembers the headers of each request.
class HeaderLog extends FakeServer {
  final headers = <Map<String, String>>[];

  @override
  Future<Response> send(Request request) {
    headers.add(request.headers);
    return super.send(request);
  }
}

/// The same tests as DeviceTests.swift and DeviceTest.kt.
void main() {
  late HeaderLog server;
  late MemoryStorage storage;
  late Device device;

  Device having({String? timeZone, List<String>? languages}) => Device(
    version: '2.1.0',
    build: '45',
    timeZone: timeZone ?? 'Europe/Paris',
    languages: languages ?? ['fr-CA', 'en'],
  );

  setUp(() {
    server = HeaderLog();
    storage = MemoryStorage();
    device = having();
  });

  Future<HyperApp> start() async {
    final app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {},
      catalogs: ['core/1'],
      device: () => device,
      cache: ScreenCache(storage),
    );
    await app.start();
    return app;
  }

  Element parse(String xml) => Element.parse(utf8.encode(xml));

  test('every request says what it comes from', () async {
    server
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home"/>');
    final app = await start();
    await app.perform(parse('<button post="/x"/>'), app.visibleScreen!);
    expect(server.headers, hasLength(3));
    for (final headers in server.headers) {
      expect(headers['Hyper-Client'], 'android; version="2.1.0"; build="45"');
      expect(headers['Hyper-Time-Zone'], 'Europe/Paris');
      expect(headers['Accept-Language'], 'fr-CA, en;q=0.9');
    }
  });

  test('nothing unsafe gets into a header', () {
    const odd = Device(version: '1"\n\\é', build: '');
    expect(odd.headers('ios'), {'Hyper-Client': 'ios; version="1"'});
  });

  test('a copy for another time zone or language is not shown', () async {
    const times = {'cache-control': 'max-age=60'};
    server
      ..on('GET /', '<app href="/home"/>', headers: times)
      ..on('GET /home', '<screen title="Home"/>', headers: times);
    await start();
    await start();
    expect(server.requests, hasLength(2));
    device = having(timeZone: 'Asia/Tokyo');
    await start();
    expect(server.requests, hasLength(4));
    device = having(timeZone: 'Asia/Tokyo', languages: ['en']);
    final app = await start();
    expect(server.requests, hasLength(6));
    // Also while the app runs.
    device = having(languages: ['en']);
    await app.perform(parse('<item get="/home"/>'), app.visibleScreen!);
    expect(server.requests, hasLength(7));
  });
}
