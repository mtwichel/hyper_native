import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The rule of nested_test.dart, for the components that have a look of their own.
void main() {
  late FakeServer server;

  Future<void> pump(WidgetTester tester, String content) async {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>')
      ..on('POST /in', '', status: 204)
      ..on('POST /out', '', status: 204);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    server.requests.clear();
  }

  for (final (name, content) in [
    ('a button in a card', '<card post="/out"><text>Out</text><button label="In" post="/in"/></card>'),
    ('a button in a banner', '<banner title="Out" post="/out"><button label="In" post="/in"/></banner>'),
    ('a chip in a card', '<card post="/out"><text>Out</text><chip post="/in">In</chip></card>'),
    (
      'a card in a list',
      '<list><card post="/out"><text>Out</text><button label="In" post="/in"/></card></list>',
    ),
  ]) {
    testWidgets('$name gets its own taps', (tester) async {
      await pump(tester, content);
      await tester.tap(find.text('In'));
      await tester.pumpAndSettle();
      expect(server.requests, ['POST /in']);
      await tester.tap(find.text('Out'));
      await tester.pumpAndSettle();
      expect(server.requests, ['POST /in', 'POST /out']);
    });
  }

  for (final (name, content) in [
    ('text', '<text post="/out">Out and about <link post="/in">In</link></text>'),
    ('row', '<list><row post="/out"><text>Out and about <link post="/in">In</link></text></row></list>'),
  ]) {
    testWidgets('a link in a $name that can be tapped gets its own taps', (tester) async {
      await pump(tester, content);
      await tester.tapOnText(find.textRange.ofSubstring('In'));
      await tester.pumpAndSettle();
      expect(server.requests, ['POST /in']);
      await tester.tapAt(tester.getTopLeft(find.textContaining('Out')) + const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(server.requests, ['POST /in', 'POST /out']);
    });
  }

  testWidgets('a chip with nothing to do leaves taps to what is around it', (tester) async {
    await pump(tester, '<card post="/out"><chip>Plain</chip></card>');
    await tester.tap(find.text('Plain'));
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /out']);
  });

  testWidgets('a tap lights up no more than the card or banner', (tester) async {
    await pump(tester, '<card post="/out"><text>A</text></card><banner title="B" post="/out"/>');
    BorderRadius? radius(String text) => tester
        .widget<InkWell>(find.ancestor(of: find.text(text), matching: find.byType(InkWell)))
        .borderRadius;
    expect(radius('A'), BorderRadius.circular(16));
    expect(radius('B'), BorderRadius.circular(12));
  });
}
