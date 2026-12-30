import 'dart:convert';

import 'package:flutter/widgets.dart' hide Element;
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/ui/hyper_controller.dart';

import 'fake_server.dart';

const tabs =
    '<tab id="menu" title="Menu" href="/menu"/>'
    '<tab id="orders" title="Orders" href="/orders"/>';

/// The same tests as LinkTests.swift, in the same order. Those that only Flutter needs are at the end.
void main() {
  late FakeServer server;
  late HyperApp app;

  HyperApp newApp() => HyperApp(
    home: Uri.parse('http://shop.test/'),
    transport: server,
    inputs: {},
    catalogs: ['core/1'],
    cache: ScreenCache(MemoryStorage()),
  );

  setUp(() {
    server = FakeServer()
      ..on('GET /', '<app>$tabs</app>')
      ..on('GET /menu', '<screen title="Menu"/>')
      ..on('GET /orders', '<screen title="Orders"/>')
      ..on('GET /orders/7', '<screen title="Order 7"/>')
      ..on('GET /receipts/7?a=b', '<screen title="Receipt" tab="orders"/>')
      ..on('GET /bag', '<screen title="Bag"/>')
      ..on('GET /sign-in', '<screen title="Sign in"/>')
      ..on('GET /sign-up', '<screen title="Sign up"/>');
    app = newApp();
  });

  /// The selected tab, and what is on its stack and sheets.
  List<String> place() => [
    app.selectedTab,
    for (final layer in app.baseLayer!.stack)
      for (final screen in layer.screens) screen.title,
  ];
  String title() => app.visibleScreen!.title;
  Future<void> perform(String xml) => app.perform(Element.parse(utf8.encode(xml)), app.visibleScreen!);

  /// The server forgets who is signed in, and gives a way back in.
  void signOut() {
    for (final path in ['/', '/menu', '/orders', '/orders/7']) {
      server.on('GET $path', '<app href="/sign-in"/>', status: 401);
    }
  }

  Future<void> signIn([String start = '']) async {
    server
      ..on('GET /menu', '<screen title="Menu"/>')
      ..on('GET /orders/7', '<screen title="Order 7"/>')
      ..on('POST /sign-in', '<app$start>$tabs</app>');
    await perform('<button post="/sign-in"/>');
  }

  test('a link opens a screen when the app was closed', () async {
    HyperController()
      ..open('http://shop.test/orders/7#top')
      ..attach(app, isRestored: false);
    await app.start();
    expect(place(), ['orders', 'Orders', 'Order 7']);
    expect(server.requests, ['GET /', 'GET /orders/7']);
  });

  test('a link opens a screen in a running app', () async {
    await app.start();
    await perform('<button get="/bag" open="sheet"/>');
    expect(await app.openLink('http://SHOP.test:80/orders/7'), isTrue);
    expect(app.selectedTab, 'orders');
    expect(title(), 'Order 7');
    // What was open is still there.
    await app.select('menu');
    expect(place(), ['menu', 'Menu', 'Bag']);
    // A path will do, as in a notification. This one is for no tab in particular.
    await app.openLink('/sign-up');
    expect(place(), ['menu', 'Menu', 'Bag', 'Sign up']);
    await app.openLink('/menu');
    expect(place(), ['menu', 'Menu']);
    await app.openLink('http://shop.test');
    expect(place(), ['menu', 'Menu']);
  });

  test('a screen that is already open is fetched again', () async {
    await app.start();
    await app.openLink('/orders/7');
    server.on('GET /orders/7', '<screen title="Order 7, ready"/>');
    await app.openLink('/orders/7');
    expect([for (final screen in app.tabs[1].layer.path) screen.title], ['Order 7, ready']);
  });

  test('other servers are refused', () async {
    await app.start();
    final before = [...server.requests];
    for (final link in [
      'https://shop.test/menu',
      'http://shop.test:8080/orders/7',
      'http://shop.test@evil.test/orders/7',
      'http://user@shop.test/orders/7',
      'http://user:word@shop.test/orders/7',
      'http://shop.test.evil.test/orders/7',
      'http://evilshop.test/orders/7',
      'http://www.shop.test/orders/7',
      '//evil.test/orders/7',
      'http:///orders/7',
      'shop://shop.test/orders/7',
      'javascript:alert(1)',
      'file:///orders/7',
      'mailto:a@shop.test',
    ]) {
      expect(await app.openLink(link), isFalse, reason: link);
    }
    expect(server.requests, before);
    expect(place(), ['menu', 'Menu']);
  });

  test('a link waits until the user has signed in', () async {
    signOut();
    await app.openLink('/orders/7');
    await app.start();
    expect(place(), ['', 'Sign in']);
    // The system may end the app meanwhile, such as while the user looks for a code in their mail.
    final saved = app.save();
    app = newApp();
    await app.start(restoring: saved);
    expect(place(), ['', 'Sign in']);
    await signIn(' start="/sign-up"');
    expect(title(), 'Order 7');
    expect(app.selectedTab, 'orders');
  });

  test('a link waits in a running app too', () async {
    await app.start();
    signOut();
    await app.openLink('/orders/7');
    expect(place(), ['', 'Sign in']);
    await signIn();
    expect(title(), 'Order 7');
    // Only once.
    await signIn();
    expect(place(), ['menu', 'Menu']);
  });

  test('a public address is shown, and then done', () async {
    signOut();
    await app.openLink('/sign-up');
    await app.start();
    expect(title(), 'Sign up');
    await signIn();
    expect(place(), ['menu', 'Menu']);
  });

  test('the server can name a start', () async {
    signOut();
    await app.start();
    await signIn(' start="/orders/7"');
    expect(app.selectedTab, 'orders');
    expect(title(), 'Order 7');
  });

  test('a screen says which tab it belongs to', () async {
    await app.start();
    await app.openLink('/receipts/7?a=b');
    expect(app.selectedTab, 'orders');
    expect(title(), 'Receipt');
    expect(app.tabs[0].layer.path, isEmpty);
    // Not when the user got there by themselves.
    await app.select('menu');
    await perform('<item get="/receipts/7?a=b"/>');
    expect(place(), ['menu', 'Menu', 'Receipt']);
  });

  test('a sheet that was opened by its address closes as a screen', () async {
    await app.start();
    await app.openLink('/bag');
    final saved = app.save();
    app = newApp();
    await app.start(restoring: saved);
    expect(title(), 'Bag');
    await perform('<button close="sheet"/>');
    expect(place(), ['menu', 'Menu']);
  });

  test('a link opens on top of what is restored', () async {
    await app.start();
    await perform('<item get="/bag"/>');
    final saved = app.save();
    app = newApp();
    await app.openLink('/sign-up');
    await app.start(restoring: saved);
    expect(place(), ['menu', 'Menu', 'Bag', 'Sign up']);
  });

  test('an address that leads nowhere does not come back', () async {
    await app.start();
    await app.openLink('/nothing');
    await signIn();
    expect(place(), ['menu', 'Menu']);
  });

  testWidgets('the system starts the app with a link, and gives it more later', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue = 'http://shop.test/orders/7';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    HyperController listen() {
      final controller = HyperController()..listenForLinks();
      addTearDown(() => WidgetsBinding.instance.removeObserver(controller));
      return controller;
    }

    final controller = listen()..attach(app, isRestored: false);
    await app.start();
    expect(title(), 'Order 7');
    // Before Flutter's own navigator, which knows no such route.
    await tester.pumpWidget(
      WidgetsApp(color: const Color(0xFF000000), builder: (_, _) => const SizedBox()),
    );
    await tester.binding.handlePushRoute('http://shop.test/sign-up');
    await tester.pump();
    expect(title(), 'Sign up');
    controller.detach(app);

    // Someone who returns to where they were has seen it.
    app = newApp();
    listen().attach(app, isRestored: true);
    await app.start();
    expect(title(), 'Menu');
  });
}
