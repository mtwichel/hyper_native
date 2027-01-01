import 'package:flutter/services.dart';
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
          <tab id="menu" title="Menu" icon="home" href="/menu"/>
          <tab id="orders" title="Orders" icon="receipt" href="/orders"/>
        </app>''')
      ..on('GET /menu', '''
        <screen title="All drinks" title-display="large"><list>
          <item title="Latte" get="/latte" open="push"/>
          <item title="Bag" get="/bag" open="sheet"/>
          <shiny/><shinier><fallback><text>Plain</text></fallback></shinier>
        </list></screen>''')
      ..on('GET /latte', '''
        <screen title="A latte">
          <toolbar><button label="Basket" icon="bag" badge="2" get="/bag" open="sheet"/>
            <button placement="secondary" label="Remove" confirm="Really?" post="/remove"/></toolbar>
          <text>Milky</text><button label="Fail" post="/fail"/>
        </screen>''')
      ..on('GET /bag', '''
        <screen title="Your bag">
          <toolbar><button placement="cancel" label="Close" close="sheet"/></toolbar>
          <form post="/orders"><list>
            <text-field name="name" label="Name"/>
            <item title="About milk" get="/milk" open="push"/>
          </list></form>
        </screen>''')
      ..on('GET /milk', '<screen title="Our milk"><empty title="Oat"/></screen>')
      ..on('GET /orders', '''
        <screen title="All orders"><list><item title="Order 7" get="/orders/7" open="push"/></list></screen>''')
      ..on('GET /orders/7', '<screen title="Order seven"/>')
      ..on('POST /remove', '', status: 204, headers: {'nav-close': 'screen'});
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        restorationScopeId: 'app',
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable());
    await tester.pumpAndSettle();
  }

  Finder shown(String text) => find.text(text).hitTestable();

  testWidgets('unknown components show a placeholder, or their fallback', (tester) async {
    await pump(tester);
    expect(find.text('Unknown component <shiny>'), findsOneWidget);
    expect(find.text('Plain'), findsOneWidget);
    expect(find.text('Unknown component <shinier>'), findsNothing);
  });

  testWidgets('one tab has no bar', (tester) async {
    server.on('GET /', '<app><tab id="menu" title="Menu" icon="home" href="/menu"/></app>');
    await pump(tester);
    expect(find.text('Latte'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('back pops in the sheet, then closes it, then pops, then returns to the first tab', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'Bag');
    await tap(tester, 'About milk');
    expect(shown('Our milk'), findsOneWidget);
    Future<bool> back() async {
      final isHandled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      return isHandled;
    }

    await back();
    expect(shown('Your bag'), findsOneWidget);
    await back();
    expect(find.text('Your bag'), findsNothing);

    await tap(tester, 'Orders');
    await tap(tester, 'Order 7');
    await back();
    expect(shown('All orders'), findsOneWidget);
    await back();
    expect(shown('Latte'), findsOneWidget);
    expect(await back(), isFalse, reason: 'leaves the app');
  });

  testWidgets(
    'an Android back gesture pops only the visible stack',
    (tester) async {
      await pump(tester);
      await tap(tester, 'Latte');
      await tap(tester, 'Orders');
      await tap(tester, 'Order 7');

      Future<void> send(String method, [double? progress]) =>
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/backgesture',
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(
                method,
                progress == null
                    ? null
                    : {
                        'touchOffset': [5.0, 300.0],
                        'progress': progress,
                        'swipeEdge': 0,
                      },
              ),
            ),
            (_) {},
          );
      await send('startBackGesture', 0);
      await send('updateBackGestureProgress', 0.5);
      await send('commitBackGesture');
      await tester.pumpAndSettle();

      expect(shown('All orders'), findsOneWidget);
      await tap(tester, 'Menu');
      expect(shown('A latte'), findsOneWidget, reason: 'the other tab stays where it was');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('an iOS edge swipe pops only the visible stack', (tester) async {
    await pump(tester);
    await tap(tester, 'Latte');
    // The edge of the content, which a rail with the tabs moves in.
    final edge = tester.getTopRight(find.byType(NavigationRail)).dx;
    await tester.dragFrom(Offset(edge + 5, 300), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(shown('Latte'), findsOneWidget);
    expect(find.text('A latte'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('dragging a sheet down closes it for good', (tester) async {
    await pump(tester);
    await tap(tester, 'Bag');
    await tester.fling(find.text('Your bag'), const Offset(0, 500), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Your bag'), findsNothing);
    await tap(tester, 'Latte');
    expect(shown('A latte'), findsOneWidget);
  });

  testWidgets('a screen reader says what an icon does, and its badge', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    await tap(tester, 'Latte');
    expect(find.bySemanticsLabel('Basket, 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a menu item asks first, and then the server closes the screen', (tester) async {
    await pump(tester);
    await tap(tester, 'Latte');
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tap(tester, 'Remove');
    expect(server.requests, isNot(contains('POST /remove')));
    expect(find.text('Really?'), findsOneWidget);
    await tap(tester, 'Remove');
    expect(server.requests, contains('POST /remove'));
    expect(find.text('A latte'), findsNothing);
  });

  testWidgets('an error without markup shows a message', (tester) async {
    await pump(tester);
    await tap(tester, 'Latte');
    await tap(tester, 'Fail');
    expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
  });

  testWidgets('returns to the same place after the system ends the app', (tester) async {
    await pump(tester);
    await tap(tester, 'Bag');
    await tester.enterText(find.byType(TextField), 'Zoe');
    await tap(tester, 'About milk');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(shown('Our milk'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shown('Zoe'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets("a screen that can't be refreshed says so, and stays where it was", (tester) async {
    await pump(tester);
    server.isDown = true;
    await tester.fling(find.text('Latte'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach the server. Showing what was here at"), findsOneWidget);
    expect(find.text('Latte'), findsOneWidget);
    server.isDown = false;
    await tester.fling(find.text('Latte'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach the server"), findsNothing);
  });
}
