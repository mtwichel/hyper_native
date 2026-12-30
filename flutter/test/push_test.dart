import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/control.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/ui/hyper_controller.dart';

import 'device_test.dart' show HeaderLog;
import 'fake_server.dart';

/// The same tests as PushTests.swift.
void main() {
  late HeaderLog server;
  late HyperApp app;

  /// What the push service has given, and what the user would answer.
  String? token;
  String? answer;
  var asked = 0;

  String? push(bool mayAsk) {
    if (mayAsk) {
      asked++;
      token = answer;
    }
    return token;
  }

  HyperApp newApp({bool canPush = true}) => HyperApp(
    home: Uri.parse('http://shop.test/'),
    transport: server,
    inputs: {},
    catalogs: ['core/1'],
    push: canPush ? push : null,
    cache: ScreenCache(MemoryStorage()),
  );

  setUp(() {
    server = HeaderLog()
      ..on('GET /', '<app href="/home" push="/devices"/>')
      ..on('GET /home', '<screen title="Home"><text id="state" tone="secondary"/></screen>')
      ..on('POST /devices', '<update target="#state" tone="success"/>');
    token = null;
    answer = 'abc';
    asked = 0;
    app = newApp();
  });

  Element parse(String xml) => Element.parse(utf8.encode(xml));
  Future<void> perform(String xml) => app.perform(parse(xml), app.visibleScreen!);
  Future<void> settled() => Future<void>.delayed(const Duration(milliseconds: 20));
  List<String> posts() => [
    for (final request in server.requests)
      if (request.startsWith('POST')) request,
  ];
  int registrations() => posts().where((post) => post.contains('devices')).length;

  test('a control asks, and the server gets the token', () async {
    await app.start();
    await settled();
    expect(asked, 0);
    expect(posts(), isEmpty);
    await perform('<button ask="push"/>');
    expect(asked, 1);
    expect(posts(), ['POST /devices token=abc&permission=granted']);
    final screen = app.visibleScreen!;
    expect(screen.content!.children.firstWhere((child) => child.id == 'state')['tone'], 'success');
    expect(screen.busy, isEmpty);
    expect(parse('<button ask="push"/>').isTappable, isTrue);
  });

  test('the server hears that the user refused', () async {
    answer = null;
    await app.start();
    await perform('<button ask="push"/>');
    expect(posts(), ['POST /devices permission=denied']);
  });

  test('a response can ask', () async {
    server.on('POST /orders', '', headers: {'hyper-ask': 'push', 'nav-open': 'push /home'});
    await app.start();
    await perform('<button post="/orders"/>');
    expect(asked, 1);
    expect(server.requests.skip(2), [
      'POST /orders',
      'GET /home',
      'POST /devices token=abc&permission=granted',
    ]);
  });

  test('a token is sent at the start, and again when it changes', () async {
    token = 'abc';
    final controller = HyperController()..attach(app, isRestored: false);
    await app.start();
    await settled();
    controller.pushTokenChanged();
    await settled();
    expect(posts(), ['POST /devices token=abc&permission=granted']);
    token = 'def';
    controller.pushTokenChanged();
    await settled();
    expect(posts().last, 'POST /devices token=def&permission=granted');
    // The user has turned them off in the settings.
    token = null;
    await app.comeBack(after: const Duration(seconds: 1));
    await settled();
    expect(posts().last, 'POST /devices token=def&permission=denied');
    expect((asked, posts().length), (0, 3));
  });

  test('what did not arrive is sent again', () async {
    token = 'abc';
    server.on('POST /devices', '', status: 503);
    await app.start();
    await settled();
    expect(app.visibleScreen!.errorMessage, isNull);
    await app.comeBack(after: const Duration(seconds: 1));
    await settled();
    expect(posts(), hasLength(2));
    // Whoever asked has to know.
    await perform('<button ask="push"/>');
    expect(app.visibleScreen!.errorMessage, isNotNull);
  });

  test('signing out tells the server which device to forget', () async {
    token = 'abc';
    await app.start();
    await settled();
    server.on('POST /sign-out', '<app href="/home"/>');
    await perform('<button post="/sign-out"/>');
    expect(server.headers[server.headers.length - 2]['Hyper-Push-Token'], 'abc');
    await perform('<button post="/other"/>');
    expect(server.headers.last['Hyper-Push-Token'], isNull);
    await settled();
    expect(registrations(), 1);
    // Someone else signs in.
    server.on('POST /sign-in', '<app href="/home" push="/devices"/>');
    await perform('<button post="/sign-in"/>');
    await settled();
    expect(registrations(), 2);
  });

  test('only an app with a push function says that it can', () async {
    await app.start();
    expect(server.headers.first['Hyper-Client'], 'android; push');
    app = newApp(canPush: false);
    await app.start();
    await perform('<button ask="push"/>');
    expect(server.headers.last['Hyper-Client'], 'android');
    expect(posts(), isEmpty);
  });
}
