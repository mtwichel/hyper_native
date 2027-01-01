import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;
  late Set<String> built;

  Future<void> pump(WidgetTester tester, String content) async {
    built = {};
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>');
    final registry = Registry(catalog: 'test/1')
      ..component('probe', (context, node) {
        built.add(node.string('name')!);
        return SizedBox(
          width: 100,
          height: node.number('height') ?? 50,
          child: Text('${node.string('name')} ${node.isRow}'),
        );
      });
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  String probes(int count) => [for (var i = 0; i < count; i++) '<probe name="$i"/>'].join();

  for (final (place, before, after) in [
    ('alone', '', ''),
    ('between lists', '<list><item title="A"/></list>', '<list><item title="B"/></list>'),
    ('in a card', '<card>', '</card>'),
    ('in a list', '<list>', '</list>'),
  ]) {
    testWidgets('a long carousel is as high as its cards, and stays lazy ($place)', (tester) async {
      await pump(tester, '$before<carousel spacing="0">${probes(1000)}</carousel>$after');
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(ListView).last).height, place == 'between lists' ? isPositive : 50);
      expect(built.length, inInclusiveRange(5, 20));
      expect(find.text('0 false'), findsOneWidget);
      await tester.drag(find.text('0 false'), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(find.text('0 false').hitTestable(), findsNothing);
      expect(built.length, lessThan(40));
    });
  }

  testWidgets('it grows for a higher card further on, and stays as high', (tester) async {
    await pump(
      tester,
      '<column><carousel>${probes(20)}<probe name="tall" height="90"/>${probes(1)}</carousel><text>Below</text></column>',
    );
    final below = tester.getTopLeft(find.text('Below')).dy;
    await tester.drag(find.text('0 false'), const Offset(-5000, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Below')).dy, below + 40);
    await tester.drag(find.text('tall false'), const Offset(5000, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Below')).dy, below + 40);
  });

  testWidgets('a card is as wide as it needs to be, or as the server says', (tester) async {
    await pump(
      tester,
      '<carousel><chip>A</chip><card><text>B</text></card></carousel>'
      '<carousel item-width="120"><card><text>C</text></card></carousel>',
    );
    expect(tester.getSize(find.text('A')).width, lessThan(50));
    double width(String text) =>
        tester.getSize(find.ancestor(of: find.text(text), matching: find.byType(Ink)).first).width;
    expect(width('B'), 280);
    expect(width('C'), 120);
  });

  testWidgets('the arrow keys and a mouse reach cards without a control', (tester) async {
    await pump(tester, '<carousel spacing="0">${probes(100)}</carousel>');
    Focus.of(tester.element(find.text('0 false'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('0 false').hitTestable(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('0 false').hitTestable(), findsOneWidget);
    await tester.drag(find.text('1 false'), const Offset(-500, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('0 false').hitTestable(), findsNothing);
  });

  testWidgets('the focus moves on to a card that is not in view', (tester) async {
    final cards = [for (var i = 0; i < 30; i++) '<button label="Card $i" post="/a"/>'].join();
    await pump(tester, '<carousel>$cards</carousel>');
    for (var i = 0; i < 27; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(find.text('Card 25').hitTestable(), findsOneWidget);
  });
}
