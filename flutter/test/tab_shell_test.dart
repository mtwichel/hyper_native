import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  setUp(() {
    server = FakeServer()
      ..on('GET /', '''
        <app>
          <tab id="home" title="Home" icon="home" href="/home"/>
          <tab id="orders" title="Orders" icon="receipt" href="/orders" badge="3"/>
        </app>''')
      ..on('GET /home', '<screen title="At home"/>')
      ..on('GET /orders', '''
        <screen title="All orders"><list>
          <item title="Order 7" get="/orders/7" open="push"/>
          ${[for (var i = 0; i < 40; i++) '<item title="Row $i"/>'].join()}
        </list></screen>''')
      ..on('GET /orders/7', '''
        <screen title="Order seven">
          <toolbar><button placement="bottom" style="primary" label="Pay" post="/pay"/></toolbar>
          <form post="/orders/7"><text-field name="note" label="Note"/></form>
        </screen>''')
      ..on('GET /both', '''
        <screen title="Both"><toolbar>
          <button placement="bottom" label="One" post="/1"/><button placement="bottom" label="Two" post="/2"/>
        </toolbar></screen>''');
  });

  const phone = Size(400, 800);
  const tablet = Size(1000, 800);

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, Size size) async {
    await resize(tester, size);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable());
    await tester.pumpAndSettle();
  }

  testWidgets('the tabs are at the side of a large window, and at the bottom of any other', (tester) async {
    await pump(tester, tablet);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.getTopLeft(find.text('Orders')).dx, lessThan(100));
    expect(find.text('3').hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined).hitTestable(), findsOneWidget);
    await tap(tester, 'Orders');
    expect(find.text('All orders').hitTestable(), findsOneWidget);

    await resize(tester, phone);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('3').hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined).hitTestable(), findsOneWidget);

    // A phone on its side.
    await resize(tester, const Size(800, 400));
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('resizing keeps the tab, the stacks, the place in a list and what was typed', (tester) async {
    await pump(tester, phone);
    await tap(tester, 'Orders');
    await tester.drag(find.text('Row 1'), const Offset(0, -80));
    await tester.pumpAndSettle();
    double place() => Scrollable.of(tester.element(find.text('Row 5'))).position.pixels;
    final before = place();
    expect(before, greaterThan(0));
    await resize(tester, tablet);
    expect(place(), before);
    await resize(tester, phone);
    expect(place(), before);

    await tester.drag(find.text('Row 1'), const Offset(0, 300));
    await tester.pumpAndSettle();
    await tap(tester, 'Order 7');
    await tester.enterText(find.byType(TextField), 'No sugar');
    final state = tester.state(find.byType(TextField));
    final requests = server.requests.length;
    for (final size in [tablet, phone, tablet]) {
      await resize(tester, size);
      expect(find.text('Order seven').hitTestable(), findsOneWidget);
      expect(find.text('No sugar'), findsOneWidget);
      // The very same one, so it also has its cursor and the keyboard.
      expect(tester.state(find.byType(TextField)), same(state));
      expect(tester.state<EditableTextState>(find.byType(EditableText)).widget.focusNode.hasFocus, isTrue);
    }
    expect(server.requests.length, requests);
  });

  testWidgets('a floating button and a bottom bar are beside the rail', (tester) async {
    await pump(tester, tablet);
    await tap(tester, 'Orders');
    await tap(tester, 'Order 7');
    final rail = tester.getRect(find.byType(NavigationRail));
    final button = tester.getRect(find.byType(FloatingActionButton));
    expect(button.right, closeTo(1000 - 16, 1));
    expect(button.bottom, closeTo(800 - 16, 1));
    server.on('GET /home', '<screen title="At home"><item title="Both" get="/both" open="push"/></screen>');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, tablet);
    await tap(tester, 'Both');
    final bar = tester.getRect(find.byType(BottomAppBar));
    expect((bar.left, bar.right, bar.bottom), (rail.right, 1000, 800));
  });
}
