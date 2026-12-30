import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart' hide Element;
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

/// The same as SignInTests.swift.
void main() {
  const page = 'https://id.test/authorize?client_id=1&state=s1&code_challenge=x';
  final opened = <String?>[];
  late FakeServer server;
  late Completer<SignInResult> result;

  setUp(() {
    opened.clear();
    result = Completer();
    server = FakeServer()
      ..on('GET /', '<app href="/sign-in"/>', status: 401)
      ..on('GET /sign-in', '''
        <screen title="Sign in"><button id="go" label="Go" post="/start"/>
        <button id="direct" get="${page.replaceAll('&', '&amp;')}" open="auth" callback="/callback"/></screen>''')
      ..on('POST /start', '', status: 204, headers: {'nav-open': 'auth /callback $page'})
      ..on(
        'GET /callback?code=c&state=s1',
        '<app href="/home"/>',
        headers: {'nav-message': 'success Welcome'},
      )
      ..on('GET /callback?cancelled=true', '', status: 204, headers: {'nav-message': 'Cancelled'})
      ..on('GET /home', '<screen title="Home"/>');
  });

  Future<HyperApp> start([String? saved]) async {
    final app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: const {},
      catalogs: const [],
      cache: ScreenCache(MemoryStorage()),
      signIn: (page) {
        opened.add(page?.toString());
        return result.future;
      },
    );
    await app.start(restoring: saved);
    return app;
  }

  Future<void> tap(HyperApp app, String id) {
    final screen = app.visibleScreen!;
    return app.tap(screen.content!.first((each) => each.id == id)!, screen);
  }

  Future<void> end(SignInResult how) async {
    result.complete(how);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    result = Completer();
  }

  test('the way back asks for the callback, and its answer counts like any other', () async {
    for (final id in ['go', 'direct']) {
      final app = await start();
      await tap(app, id);
      expect(opened.last, page);
      await end(const SignInReturned('com.example.app:/sign-in?code=c&state=s1#_'));
      expect(server.requests.skip(server.requests.length - 2), [
        'GET /callback?code=c&state=s1',
        'GET /home',
      ]);
      expect(app.visibleScreen?.title, 'Home');
      expect(app.message?.text, 'Welcome');
    }
  });

  test("someone else's callback is refused without a request", () async {
    for (final address in [
      'x:/?code=evil&state=s2',
      'x:/?code=evil',
      'x:/',
      'x:/?state=s2&state=s1',
      'x:/?code=evil#state=s1',
      'x:/?state=%zz',
    ]) {
      final app = await start();
      await tap(app, 'go');
      await end(SignInReturned(address));
      expect(server.requests.last, 'POST /start', reason: address);
      expect(app.message?.text, "Signing in didn't work. Please try again.");
      expect(app.visibleScreen?.title, 'Sign in');
    }
  });

  test('only the latest sign-in counts', () async {
    final app = await start();
    await tap(app, 'go');
    final first = result;
    result = Completer();
    await tap(app, 'go');
    first.complete(const SignInReturned('x:/?code=c&state=s1'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(server.requests.last, 'POST /start');
    await end(const SignInReturned('x:/?code=c&state=s1'));
    expect(server.requests.last, 'GET /home');
  });

  test('the server hears of a cancelled one, and the user stays where they were', () async {
    final app = await start();
    await tap(app, 'go');
    await end(const SignInCancelled());
    expect(server.requests.last, 'GET /callback?cancelled=true');
    expect(app.visibleScreen?.title, 'Sign in');
    expect(app.message?.text, 'Cancelled');
    server.on('GET /callback?cancelled=true', '', status: 404);
    await tap(app, 'go');
    await end(const SignInCancelled());
    expect(app.visibleScreen?.errorMessage, isNull);
  });

  test("a page that can't be opened says so", () async {
    final app = await start();
    await tap(app, 'go');
    await end(const SignInFailed());
    expect(server.requests.last, 'POST /start');
    expect(app.message?.text, "Couldn't open the page to sign in.");
  });

  test('an address without a state, or that is not on the web, does not open', () async {
    for (final open in [
      'auth /callback https://id.test/authorize',
      'auth https://evil.test/callback https://id.test/?state=1',
      'auth /callback javascript:alert(1)//?state=1',
      'auth /callback mailto:a@b.test?state=1',
      'auth /callback',
    ]) {
      server.on('POST /start', '', status: 204, headers: {'nav-open': open});
      final app = await start();
      await tap(app, 'go');
      expect(opened, isEmpty, reason: open);
    }
  });

  test('a sign-in goes on after the system ended the app', () async {
    final app = await start();
    await tap(app, 'go');
    final saved = app.save();
    await end(const SignInFailed());
    final next = await start(saved);
    expect(opened, [page, null]);
    await end(const SignInReturned('x:/?code=c&state=s1'));
    expect(next.visibleScreen?.title, 'Home');
    expect(next.save(), isNot(contains('s1')));
  });

  testWidgets('the plugin gets the address, and what it returns is used', (tester) async {
    MethodCall? call;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.hypernative/sign_in'),
      (each) async {
        call = each;
        return 'com.example.app:/?code=c&state=s1';
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(),
          transport: server,
          authScheme: 'com.example.app',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(call?.arguments, {'url': page, 'scheme': 'com.example.app'});
    expect(server.requests.last, 'GET /home');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}
