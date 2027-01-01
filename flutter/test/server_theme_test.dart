import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/server_theme.dart';
import 'package:hyper_native/src/ui/bars.dart';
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

  for (final (place, size, tabs) in [
    ('at the bottom', const Size(400, 800), NavigationBar),
    ('at the side', const Size(800, 600), NavigationRail),
  ]) {
    testWidgets('bars can be read in the color of the server and that of the app, tabs $place', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      server.on(
        'GET /',
        '<app theme="/theme"><tab id="a" title="A" href="/home"/><tab id="b" title="B" href="/other"/></app>',
      );
      server.on('GET /home', '''
      <screen title="Large" title-display="large"><toolbar><button label="Edit" get="/a"/>
        <button icon="add" label="Add" get="/a"/><text placement="leading">Hi</text></toolbar>
        <button label="Go" get="/other"/></screen>''');
      server.on(
        'GET /other',
        '<screen title="Small"><toolbar><button label="Save" get="/a"/></toolbar></screen>',
      );
      Color? drawn(String text) => tester
          .widget<RichText>(find.descendant(of: find.text(text), matching: find.byType(RichText)).first)
          .text
          .style
          ?.color;

      Future<void> show(String colors, ThemeData theme) async {
        server.on('GET /theme', '<theme>$colors</theme>');
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: HyperView(
              key: UniqueKey(),
              url: Uri.parse('http://shop.test/'),
              registry: Registry(),
              transport: server,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> check(Color bar, Color onBar) async {
        expect(tester.widget<SliverAppBar>(find.byType(SliverAppBar)).backgroundColor, bar);
        for (final text in ['Large', 'Edit', 'Hi']) {
          expect(drawn(text), onBar, reason: text);
        }
        expect(IconTheme.of(tester.element(find.byIcon(Icons.add))).color, onBar);
        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        final small = find.widgetWithText(AppBar, 'Small');
        expect(tester.widget<AppBar>(small).backgroundColor, bar);
        expect([drawn('Small'), drawn('Save')], [onBar, onBar]);
        expect(
          tester
              .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
                find.descendant(of: small, matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)),
              )
              .value
              .statusBarBrightness,
          readableOn(bar) == Colors.white ? Brightness.dark : Brightness.light,
        );
      }

      const teal = Color(0xFF003322);
      const yellow = Color(0xFFFFFF00);
      final own = ThemeData(
        appBarTheme: const AppBarTheme(
          backgroundColor: yellow,
          foregroundColor: Colors.purple,
          titleTextStyle: TextStyle(color: Colors.purple, fontSize: 21),
        ),
        navigationBarTheme: const NavigationBarThemeData(backgroundColor: teal),
        navigationRailTheme: const NavigationRailThemeData(backgroundColor: teal),
      );
      await show('<color name="bar" value="#003322"/>', own);
      expect([drawn('A'), drawn('B')], [Colors.white, Colors.white]);
      await check(teal, Colors.white);
      await show('<color name="bar" value="#003322"/><color name="on-bar" value="#ffff00"/>', ThemeData());
      expect(
        tester
            .widget<Material>(find.descendant(of: find.byType(tabs), matching: find.byType(Material)).first)
            .color,
        teal,
      );
      expect(drawn('B'), yellow);
      await check(teal, yellow);
      // Without the server's, the app has its own.
      await show('', own);
      expect(drawn('B'), Colors.white);
      await check(yellow, Colors.purple);
      await show('', ThemeData(appBarTheme: const AppBarTheme(backgroundColor: yellow)));
      await check(yellow, Colors.black);
    });
  }

  testWidgets('text and buttons are drawn as the theme of the app has them', (tester) async {
    server.on('GET /', '<app href="/home"/>');
    server.on('GET /home', '''
      <screen title="Home"><text style="title">Big</text><text style="caption">Small</text>
        <button label="Fill" style="primary" get="/a"/><button label="Line" style="outlined" get="/a"/>
        <button label="Red" style="outlined" role="destructive" get="/a"/></screen>''');
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3)));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: const ColorScheme.light(primary: Colors.brown, onPrimary: Colors.yellow),
          textTheme: const TextTheme(headlineSmall: TextStyle(fontSize: 31, fontWeight: FontWeight.w900)),
          filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape)),
          outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: shape)),
        ),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
        ),
      ),
    );
    await tester.pumpAndSettle();
    RichText drawn(String text) =>
        tester.widget<RichText>(find.descendant(of: find.text(text), matching: find.byType(RichText)));
    expect(drawn('Big').text.style?.fontSize, 31);
    expect(drawn('Big').text.style?.fontWeight, FontWeight.w900);
    expect(drawn('Big').textScaler.scale(31), 62);
    expect(drawn('Small').text.style?.fontSize, 12);
    expect(drawn('Fill').text.style?.color, Colors.yellow);
    expect(drawn('Red').text.style?.color, const ColorScheme.light().error);
    for (final type in [FilledButton, OutlinedButton]) {
      final button = find.descendant(of: find.byType(type), matching: find.byType(Material)).first;
      expect(
        (tester.widget<Material>(button).shape! as RoundedRectangleBorder).borderRadius,
        shape.borderRadius,
      );
    }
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
