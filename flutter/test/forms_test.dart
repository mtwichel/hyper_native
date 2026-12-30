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
  Future<void> start(String screen) async {
    server
      ..on('GET /', '<app href="/form"/>')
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
}
