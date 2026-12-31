import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/codes.dart';
import 'package:hyper_native/src/ui/code_image_view.dart';
import 'package:material_ui/material_ui.dart' hide Element;
import 'package:zxing_lib/common.dart';
import 'package:zxing_lib/zxing.dart';

import 'fake_server.dart';

/// QR codes and barcodes, read back from what is drawn. CodeImageTests.swift, CodeImageTest.kt and
/// code-image.test.ts have the same.
void main() {
  Future<void> show(WidgetTester tester, String xml) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$xml</screen>');
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: ThemeData.dark(),
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  String escaped(String value) =>
      value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');

  /// Reads the pixels of the first code as a scanner would.
  Future<String> scan(WidgetTester tester, double scale) async {
    final painting = find.descendant(of: find.byType(CodeImageView), matching: find.byType(ColoredBox)).first;
    final box = tester.renderObject<RenderBox>(painting);
    RenderObject boundary = box;
    while (!boundary.isRepaintBoundary) {
      boundary = boundary.parent!;
    }
    final area = box.localToGlobal(Offset.zero, ancestor: boundary) & box.size;
    final (width, height, bytes) = (await tester.runAsync(() async {
      final image = await (boundary.debugLayer! as OffsetLayer).toImage(area, pixelRatio: scale);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      return (image.width, image.height, data!.buffer.asUint8List());
    }))!;
    final gray = Uint8List.fromList([for (var i = 0; i < bytes.length; i += 4) bytes[i]]);
    expect(gray.toSet(), {0, 255}, reason: 'black, white and sharp');
    final source = RGBLuminanceSource.orig(width, height, gray);
    return MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(source))).text;
  }

  // Long enough for a large code, and without the repeats that look like its corners.
  final long = String.fromCharCodes([for (var i = 0; i < 300; i++) 97 + (i * i * 7 + i) % 25]);

  for (final scale in [1.0, 2.0, 3.0]) {
    testWidgets('a QR code can be read back at $scale', (tester) async {
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = Size(411, 800) * scale;
      addTearDown(tester.view.reset);
      for (final value in ['1', 'https://shop.test/gift/7?a=1&b=2', 'Größe 山 👩‍🚀', long]) {
        await show(tester, '<code-image value="${escaped(value)}"/>');
        expect(await scan(tester, scale), value);
      }
    });

    testWidgets('a barcode can be read back at $scale', (tester) async {
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = Size(411, 800) * scale;
      addTearDown(tester.view.reset);
      for (final value in ['7', '123', '1234567890', 'Gift-123456', 'a1234567b', '~ }{|"<']) {
        await show(tester, '<code-image kind="code-128" value="${escaped(value)}"/>');
        expect(await scan(tester, scale), value);
      }
    });
  }

  test('codes are the ones that other encoders make', () {
    String bits(List<bool> row) => [for (final isDark in row) isDark ? 1 : 0].join();
    expect(
      [
        for (final row in codeOf(CodeKind.qr, 'HYPER')!)
          int.parse(bits(row), radix: 2).toRadixString(16).padLeft(6, '0'),
      ].join(' '),
      '1fc67f 105f41 17485d 17485d 17515d 104541 1fd57f 000b00 154612 0f244c 0a4d1f 101c42 1ff55c 0012aa '
      '1fcae7 1047b0 1752e7 174462 17591d 104c72 1fdd5f',
    );
    expect(
      bits(codeOf(CodeKind.code128, 'Gift-123456')!.single),
      '1101001000011010001000100001101001011000010010011110100100110111001011101111010110011100100010110001'
      '1100010110111100100101100011101011',
    );
  });

  test("a value that doesn't fit gives nothing", () {
    expect(codeOf(CodeKind.qr, 'x' * 2331), hasLength(177));
    for (final (kind, value) in [
      (CodeKind.qr, ''),
      (CodeKind.qr, 'x' * 2332),
      (CodeKind.code128, 'é'),
      (CodeKind.code128, 'x' * 81),
      (null, 'x'),
    ]) {
      expect(codeOf(kind, value), null);
    }
  });

  testWidgets("its label is read, and a debug build says what it can't draw", (tester) async {
    await show(
      tester,
      '<code-image value="A" label="Gift card"/><code-image kind="code-128" value="A"/>'
      '<code-image kind="code-128" value="é"/>',
    );
    expect(find.bySemanticsLabel('Gift card'), findsOneWidget);
    expect(find.bySemanticsLabel('Barcode'), findsOneWidget);
    expect(find.text("<code-image> can't draw its value as code-128"), findsOneWidget);
  });
}
