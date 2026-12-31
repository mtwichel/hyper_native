import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/server_theme.dart';
import 'package:hyper_native/src/ui/server_colors.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same tests as ServerThemeTests.swift.
void main() {
  late FakeServer server;
  late MemoryStorage storage;
  late HyperApp app;

  void theme(String accent) => server.on(
    'GET /theme',
    '<theme><color name="accent" value="$accent" dark="#AABBCC"/></theme>',
    headers: {'etag': '"$accent"'},
  );

  setUp(() {
    storage = MemoryStorage();
    server = FakeServer()
      ..on('GET /', '<app href="/home" theme="/theme"/>')
      ..on('GET /home', '<screen title="Home"><text tone="success">Hello</text></screen>')
      ..on('POST /out', '<app href="/home"/>');
    theme('#112233');
  });

  /// As if the process had ended.
  Future<void> start() async {
    app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {},
      catalogs: ['core/1'],
      cache: ScreenCache(storage),
    );
    await app.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  Element parse(String xml) => Element.parse(utf8.encode(xml));
  Future<void> signOut() => app.perform(parse('<button post="/out"/>'), app.visibleScreen!);
  int? accent() => app.theme.colors['accent']?.light;
  List<String> asked() => [
    for (final request in server.requests)
      if (request.startsWith('GET /theme')) request,
  ];

  test('the theme is fetched and saved', () async {
    await start();
    expect(app.theme.colors, {'accent': (light: 0xFF112233, dark: 0xFFAABBCC)});
    server.isDown = true;
    await start();
    expect(app.shellError, isNotNull);
    expect(accent(), 0xFF112233);
  });

  test('the saved one shows until a new one arrives', () async {
    await start();
    theme('#445566');
    int? before;
    server.during['GET /'] = () async => before = accent();
    await start();
    expect(before, 0xFF112233);
    expect(accent(), 0xFF445566);
    await start();
    expect(asked(), ['GET /theme', 'GET /theme', 'GET /theme 304']);
    expect(accent(), 0xFF445566);
  });

  test('a new theme replaces the last one whole', () async {
    await start();
    server.on('GET /theme', '<theme><color name="row" value="#010203"/></theme>');
    await start();
    expect(app.theme.colors, {'row': (light: 0xFF010203, dark: 0xFF010203)});
  });

  test('a bad answer changes nothing', () async {
    await start();
    for (final (xml, status) in [
      ('', 500),
      ('<app href="/sign-in"/>', 401),
      ('<screen/>', 200),
      ('<theme>', 200),
    ]) {
      server.on('GET /theme', xml, status: status);
      await start();
      expect(accent(), 0xFF112233, reason: xml);
      expect(app.visibleScreen?.title, 'Home');
    }
  });

  test("a shell without a theme goes back to the app's own", () async {
    await start();
    await signOut();
    expect(app.theme.colors, isEmpty);
    expect(storage.files['theme.json'], isNull);
  });

  test('an answer for an earlier shell is dropped', () async {
    server.during['GET /theme'] = signOut;
    await start();
    expect(app.theme.colors, isEmpty);
    expect(storage.files['theme.json'], isNull);
  });

  test('a theme on another server is not fetched', () async {
    server.on('GET /', '<app href="/home" theme="http://other.test/theme"/>');
    await start();
    expect(asked(), isEmpty);
  });

  test('a color that can not be read is left out', () {
    final theme = ServerTheme.of(
      parse('''
        <theme>
          <color name="accent" value="red"/><color name="row" value="#12345"/><color name="danger" value="#+12345"/>
          <color name="warning" value="#123456" dark="black"/><color value="#123456"/><color name="success" value="#00fF00"/>
        </theme>'''),
    );
    expect(theme.colors, {'success': (light: 0xFF00FF00, dark: 0xFF00FF00)});
  });

  test('what the server leaves out stays as the app has it', () {
    final server = ServerTheme.of(
      parse('<theme><color name="accent" value="#ffff00"/><color name="row" value="#010203"/></theme>'),
    );
    final light = ThemeData(colorScheme: const ColorScheme.light(surfaceContainerLow: Colors.cyan));
    final merged = mergeTheme(light, server).colorScheme;
    expect(merged.primary, const Color(0xFFFFFF00));
    expect(merged.onPrimary, Colors.black);
    expect(merged.surfaceContainerLowest, const Color(0xFF010203));
    expect(merged.surfaceContainerLow, Colors.cyan);
    expect(merged.error, light.colorScheme.error);
    final dark = mergeTheme(ThemeData(brightness: Brightness.dark), server).colorScheme;
    expect(dark.surfaceContainerHigh, const Color(0xFF010203));
    expect(mergeTheme(light, const ServerTheme()), same(light));
  });

  testWidgets('screens are drawn in the colors of the server', (tester) async {
    server.on(
      'GET /theme',
      '<theme><color name="success" value="#010203"/><color name="background" value="#f0f1f2"/></theme>',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    final text = tester.widget<RichText>(
      find.descendant(of: find.text('Hello'), matching: find.byType(RichText)),
    );
    expect(text.text.style?.color, const Color(0xFF010203));
    final scheme = Theme.of(tester.element(find.text('Hello'))).colorScheme;
    expect(scheme.surfaceContainerLow, const Color(0xFFF0F1F2));
  });
}
