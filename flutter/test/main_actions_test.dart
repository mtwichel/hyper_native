import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  Future<void> open(WidgetTester tester, String buttons) async {
    // As wide as a phone, where the tabs are at the bottom.
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    server = FakeServer()
      ..on('GET /', '<app><tab id="a" title="Menu" href="/a"/><tab id="b" title="Bag" href="/b"/></app>')
      ..on(
        'GET /a',
        '<screen title="Menu"><toolbar>$buttons</toolbar><form id="bag" post="/order"><text-field name="note" value="Hot"/></form>'
            '<list>${[for (var i = 0; i < 30; i++) '<item title="Row $i"/>'].join()}</list></screen>',
      )
      ..on('POST /order', '<update target="#none"/>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(catalog: 'test/1'),
          transport: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final placement in ['floating', 'pinned']) {
    testWidgets('a $placement button stays with the tabs, off the end of the content', (tester) async {
      await open(tester, '<button placement="$placement" label="Order" badge="3" submit="bag"/>');
      expect(find.text('3'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      final button = tester.getRect(find.text('Order'));
      expect(button.bottom, lessThanOrEqualTo(tester.getRect(find.byType(NavigationBar)).top));

      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Row 29')).bottom, lessThan(tester.getRect(find.text('Order')).top));

      await tester.tap(find.text('Order'));
      await tester.pumpAndSettle();
      expect(server.requests.last, contains('POST /order'));

      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Order')).bottom, lessThan(500));
    });

    testWidgets('a disabled $placement button does nothing', (tester) async {
      await open(tester, '<button placement="$placement" label="Order" disabled="true" submit="bag"/>');
      final before = server.requests.length;
      await tester.tap(find.text('Order'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(server.requests.length, before);
    });
  }
}
