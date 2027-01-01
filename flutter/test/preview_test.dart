import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

/// PreviewTests.swift, PreviewTest.kt and preview.test.ts have the same.
void main() {
  final registry = Registry(catalog: 'coffee/1')
    ..component(
      'drink-card',
      (context, node) => Container(
        width: 280,
        height: 60,
        padding: const EdgeInsets.all(16),
        color: Theme.of(context).colorScheme.primary,
        child: Text('${node.string('name')} ${node.string('price')}'),
      ),
    )
    ..input(
      'star-rating',
      initial: (_) => '0',
      (context, node) => TextButton(
        onPressed: () => node.value = '${int.parse(node.value) + 1}',
        child: Text('${node.value} stars'),
      ),
    );
  late SentRequests sent;
  setUp(() => sent = SentRequests());

  Future<void> draw(WidgetTester tester, String markup, {Color color = Colors.orange}) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: color)),
      home: Center(
        child: RepaintBoundary(
          child: HyperPreview(markup, registry: registry, sent: sent),
        ),
      ),
    ),
  );

  testWidgets('a picture changes with the markup and the theme', (tester) async {
    Future<({int width, List<int> pixels})> picture(String markup, {Color color = Colors.orange}) async {
      await draw(tester, markup, color: color);
      await tester.pumpAndSettle();
      final box = tester.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: find.byType(HyperPreview), matching: find.byType(RepaintBoundary)).first,
      );
      return (await tester.runAsync(() async {
        final image = await box.toImage();
        final pixels = (await image.toByteData())!.buffer.asUint8List();
        return (width: image.width, pixels: pixels);
      }))!;
    }

    const latte = '<drink-card name="Latte" price="\$4.50"/>';
    final first = await picture(latte);
    expect(first.width, 280);
    expect((await picture(latte)).pixels, first.pixels);
    // Of another length, since the font of tests draws every letter as the same box.
    expect((await picture('<drink-card name="Tea" price="\$4.50"/>')).pixels, isNot(first.pixels));
    expect((await picture(latte, color: Colors.blue)).pixels, isNot(first.pixels));
  });

  testWidgets('a tap says what would have been sent', (tester) async {
    await draw(tester, '''
      <drink-card name="Latte" get="/menu/latte?size=large" open="push"/>
      <drink-card name="Mocha" delete="/bag/7" confirm="Remove it?"/>
      <form post="/reviews" id="review"><star-rating name="stars" value="4"/><text-field name="words"/></form>
      <button label="Send" submit="review"/>''');
    await tester.tap(find.textContaining('Latte'));
    await tester.tap(find.textContaining('Mocha'));
    await tester.tap(find.text('4 stars'));
    await tester.pump();
    expect(find.text('5 stars'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Very good');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    // No screen opened, so everything is still there.
    await tester.tap(find.textContaining('Latte'));
    await tester.pumpAndSettle();
    expect(sent.requests, [
      'GET /menu/latte?size=large',
      'DELETE /bag/7',
      'POST /reviews stars=5&words=Very+good',
      'GET /menu/latte?size=large',
    ]);
  });

  testWidgets('an input that saves itself', (tester) async {
    await draw(tester, '<star-rating name="stars" put="/stars"/>');
    await tester.tap(find.text('0 stars'));
    await tester.pumpAndSettle();
    expect(sent.requests, ['PUT /stars stars=1']);
  });

  testWidgets('what is wrong is said, and new markup is drawn', (tester) async {
    await draw(tester, '<text>');
    expect(tester.widget<Text>(find.byType(Text)).data, isNotEmpty);
    await draw(tester, '<text>Good</text>');
    expect(find.text('Good', findRichText: true), findsOneWidget);
  });

  testWidgets('a whole screen', (tester) async {
    await draw(tester, '<screen title="Menu"><list><item title="Latte" get="/menu/latte"/></list></screen>');
    await tester.pumpAndSettle();
    expect(find.text('Menu'), findsOneWidget);
    await tester.tap(find.text('Latte'));
    await tester.pumpAndSettle();
    expect(sent.requests, ['GET /menu/latte']);
  });
}
