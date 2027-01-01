import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// Built-in pictures, and what shows when there is none. BuiltInImageTests.swift and built-in-image.test.ts
/// have the same.
void main() {
  MemoryImage picture() => MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    ),
  );
  final logo = picture();
  final gone = picture();

  Future<List<String>> show(WidgetTester tester, String xml) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$xml</screen>');
    final warnings = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => warnings.add(message ?? '');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry()
            ..image('logo', logo)
            ..image('gone', gone),
          transport: server,
        ),
      ),
    );
    // Decoding a picture takes real time.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    debugPrint = print;
    return warnings;
  }

  Finder from(ImageProvider provider) =>
      find.byWidgetPredicate((widget) => widget is Image && widget.image == provider);

  testWidgets('a built-in picture comes before an address, and an unknown one is reported', (tester) async {
    final warnings = await show(
      tester,
      '<row><image asset="logo" src="/a.png" label="A" zoom="true"/><image asset="nope" src="/b.png"/><image asset="never"/></row>',
    );
    expect(from(logo), findsOneWidget);
    expect(from(const NetworkImage('http://shop.test/a.png')), findsNothing);
    expect(from(const NetworkImage('http://shop.test/b.png')), findsOneWidget);
    expect(warnings.where((warning) => warning.contains('No picture')), [
      for (final name in ['nope', 'never'])
        'HyperNative: No picture is registered as "$name", for the asset of <image>.',
    ]);
    await tester.tap(from(logo));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(InteractiveViewer), matching: from(logo)), findsOneWidget);
  });

  testWidgets("an image says what shows when it can't be loaded, at the same size", (tester) async {
    await show(
      tester,
      '<row><image asset="logo" ratio="2"/><image src="/a.png" ratio="2" fallback-asset="gone" fallback-icon="bag"/>'
      '<image src="/a.png" ratio="2" fallback-icon="bag"/><image src="/a.png" ratio="2"/></row>',
    );
    expect(from(gone), findsOneWidget);
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    final frames = find.byType(AspectRatio);
    expect({for (var i = 0; i < 4; i++) tester.getSize(frames.at(i))}, hasLength(1));
    expect(tester.getSize(from(gone)), tester.getSize(frames.first));
  });

  testWidgets('an avatar has both', (tester) async {
    await show(
      tester,
      '<row><avatar name="Ada" asset="logo"/><avatar name="Bo" src="/b.png" fallback-asset="gone"/>'
      '<avatar name="Cy" fallback-icon="bag"/><avatar name="Di" src="/d.png"/></row>',
    );
    expect(from(logo), findsOneWidget);
    expect(from(gone), findsOneWidget);
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
    expect(find.text('D'), findsOneWidget);
    for (final letter in ['A', 'B', 'C']) {
      expect(find.text(letter), findsNothing);
    }
  });
}
