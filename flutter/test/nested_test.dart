import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  Future<void> pump(WidgetTester tester, String content) async {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>')
      ..on('POST /accept', '', status: 204)
      ..on('POST /open', '', status: 204);
    final registry = Registry(catalog: 'test/1')
      ..component(
        'person',
        (context, node) => Row(
          children: [
            SizedBox(width: 200, height: 60, child: Text(node.string('name') ?? '')),
            ...node.children,
          ],
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
    server.requests.clear();
  }

  const nested = '<person name="Zoe" post="/open"><button label="Accept" post="/accept"/></person>';

  testWidgets('a control inside another gets its own taps', (tester) async {
    await pump(tester, nested);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /accept']);
    await tester.tap(find.text('Zoe'));
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /accept', 'POST /open']);
  });

  testWidgets('while one is busy, a tap on it does nothing, and the other still works', (tester) async {
    await pump(tester, nested);
    final answer = Completer<void>();
    server.during['POST /accept'] = () => answer.future;
    await tester.tap(find.text('Accept'));
    await tester.pump();
    await tester.tap(find.text('Accept'));
    await tester.pump();
    expect(server.requests, ['POST /accept']);
    await tester.tap(find.text('Zoe'));
    await tester.pump();
    expect(server.requests, ['POST /accept', 'POST /open']);
    answer.complete();
    await tester.pumpAndSettle();
  });

  for (final (name, content) in [
    ('a button', nested),
    ('a component', '<person name="Zoe" post="/open"><text post="/accept">Accept</text></person>'),
  ]) {
    testWidgets('a screen reader and a keyboard reach both, with $name inside', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, content);
      for (final label in ['Zoe', 'Accept']) {
        final node = tester.getSemantics(find.text(label));
        expect(node.label, label);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      }
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      expect(server.requests, unorderedEquals(['POST /open', 'POST /accept']));
      semantics.dispose();
    });
  }
}
