import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;
  late List<bool> areRows;

  Future<void> pump(WidgetTester tester, String content, {String attributes = ''}) async {
    areRows = [];
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home" $attributes>$content</screen>');
    final registry = Registry(catalog: 'test/1')
      ..component('probe', (context, node) {
        areRows.add(node.isRow);
        return const Text('Probe');
      });
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  final rows = [for (var i = 0; i < 1000; i++) '<item title="Row $i"/>'].join();

  for (final display in ['inline', 'large']) {
    testWidgets('a header scrolls away with a long list, which stays lazy ($display title)', (tester) async {
      await pump(
        tester,
        '<column><text>Header</text></column><list>$rows</list><text>Footer</text>',
        attributes: 'title-display="$display"',
      );
      expect(find.text('Header'), findsOneWidget);
      expect(find.textContaining('Row ').evaluate().length, lessThan(30));
      await tester.drag(find.text('Row 2'), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Header').hitTestable(), findsNothing);
      expect(find.textContaining('Row ').evaluate().length, lessThan(30));
    });
  }

  testWidgets('what is around a list is not a row, and lines up with it', (tester) async {
    await pump(tester, '<probe/><list><probe/></list><form><probe/><list><text>A</text></list></form>');
    expect(areRows, [false, true, false]);
    expect(tester.getTopLeft(find.text('Probe').first).dx, 16);
    expect(find.text('A'), findsOneWidget);
  });

  testWidgets('a header above an empty state has the same margins', (tester) async {
    await pump(tester, '<text>Header</text><empty title="None"/>');
    expect(tester.getTopLeft(find.text('Header')).dx, 16);
    expect(find.text('None'), findsOneWidget);
  });

  testWidgets('a trigger on a list still works', (tester) async {
    await pump(
      tester,
      '<text>Header</text><list get="/more" trigger="appear" target="this"><item title="Old"/></list>',
    );
    expect(server.requests, contains('GET /more'));
  });

  testWidgets('a list in a column is drawn, with a warning', (tester) async {
    final printed = <String?>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    await pump(tester, '<column><list><item title="A"/></list></column>');
    debugPrint = original;
    expect(tester.takeException(), isNull);
    expect(find.text('A'), findsOneWidget);
    expect(
      printed.where((line) => line!.contains('A <list> or <grid> scrolls with its screen')),
      hasLength(1),
    );
  });
}
