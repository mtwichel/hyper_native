import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  Future<void> pump(WidgetTester tester, String screen) async {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', screen)
      ..on('POST /fill', '<update target="#s" swap="inner"><item title="One"/><item title="Two"/></update>')
      ..on('POST /empty', '<update target="#s" swap="inner"/>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  const buttons =
      '<toolbar><button label="Fill" post="/fill"/><button label="Empty" post="/empty"/></toolbar>';

  testWidgets('a slot in a list takes no space until it is filled, with a row for each child', (
    tester,
  ) async {
    await pump(
      tester,
      '<screen title="S">$buttons<list><section><item title="A"/><slot id="s"/><item title="B"/></section></list></screen>',
    );
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    final gap = y('B') - y('A');
    expect(gap, lessThan(60));
    await tap(tester, 'Fill');
    expect(y('One') - y('A'), gap);
    expect(y('Two') - y('One'), gap);
    expect(y('B') - y('Two'), gap);
    await tap(tester, 'Empty');
    expect(find.text('One'), findsNothing);
    expect(y('B') - y('A'), gap);
  });

  testWidgets('a slot outside a list adds no gap', (tester) async {
    await pump(tester, '<screen title="S">$buttons<text>A</text><slot id="s"/><text>B</text></screen>');
    double gap() => tester.getTopLeft(find.text('B')).dy - tester.getBottomLeft(find.text('A')).dy;
    expect(gap(), 12);
    await tap(tester, 'Fill');
    expect(find.text('Two'), findsOneWidget);
    await tap(tester, 'Empty');
    expect(gap(), 12);
  });

  testWidgets('a slot can hold a whole list', (tester) async {
    await pump(tester, '<screen title="S"><slot id="s"><list><item title="A"/></list></slot></screen>');
    expect(find.text('A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
