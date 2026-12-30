import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/links.dart';
import 'package:hyper_native/src/core/message.dart';
import 'package:hyper_native/src/core/screen_cache.dart';

import 'fake_server.dart';

/// The same as LinksTests.swift.
void main() {
  final base = Uri.parse('http://shop.test/menu/');
  final opened = <String>[];
  Message? answer;

  late FakeServer server;

  /// An app whose home screen has these elements.
  Future<HyperApp> start(String xml) async {
    server
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$xml</screen>');
    final app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: const {},
      catalogs: const [],
      cache: ScreenCache(MemoryStorage()),
      schemes: {'mailto', 'javascript'},
      openExternally: (url) async {
        opened.add('$url');
        return answer;
      },
    );
    await app.start();
    return app;
  }

  Future<void> tap(HyperApp app, String id) {
    final screen = app.visibleScreen!;
    return app.tap(screen.content!.first((each) => each.id == id)!, screen);
  }

  setUp(() {
    server = FakeServer();
    opened.clear();
    answer = null;
  });

  test('http and https always open, and other schemes only if the app lists them', () {
    final none = Schemes();
    expect('${none.resolve('https://a.test/', base)}', 'https://a.test/');
    expect('${none.resolve('HTTPS://a.test/', base)}', 'https://a.test/');
    expect('${none.resolve('help.pdf', base)}', 'http://shop.test/menu/help.pdf');
    expect(none.resolve('mailto:a@b.test', base), isNull);
    final some = Schemes({'MailTo', 'webcal://', 'sms:'});
    expect(some.resolve('mailto:a@b.test?subject=Hi there', base)?.scheme, 'mailto');
    expect('${some.resolve('WEBCAL://a.test/c.ics', base)}', 'webcal://a.test/c.ics');
    expect('${some.resolve('sms:+15550100', base)}', 'sms:+15550100');
    expect(some.resolve('tel:+15550100', base), isNull);
  });

  test('no setting allows a scheme that runs code', () {
    final schemes = Schemes({
      'javascript',
      ' JavaScript:',
      'java\nscript',
      'data',
      'vbscript',
      'blob',
      'file',
      '',
    });
    for (final address in [
      'javascript:alert(1)',
      'JAVASCRIPT:alert(1)',
      ' \n\tjavascript:alert(1)',
      '\u0001javascript:alert(1)',
      'java\nscript:alert(1)',
      'java\tscript:alert(1)',
      'javascript\r\n:alert(1)',
      'data:text/html,x',
      'DA\tTA:text/html,x',
      'vbscript:x',
      'blob:http://shop.test/1',
      'file:///etc/passwd',
      'File:///x',
    ]) {
      // As a browser would read what this app hands to it.
      final url = schemes.resolve(address, base);
      expect(url == null || url.isScheme('http'), isTrue, reason: address);
    }
  });

  test('the user is told if nothing can open it', () async {
    final app = await start('<button id="mail" get="mailto:a@b.test" open="browser"/>');
    await tap(app, 'mail');
    expect(opened, ['mailto:a@b.test']);
    expect(app.message, isNull);
    answer = Message('Nothing can open it');
    await tap(app, 'mail');
    expect(app.message, answer);
  });

  test('a scheme that is not allowed does nothing', () async {
    final app = await start('''
      <button id="call" get="tel:1" open="browser"/>
      <button id="evil" get="java&#10;script:alert(1)" open="browser"/>''');
    await tap(app, 'call');
    await tap(app, 'evil');
    expect(opened, isEmpty);
    expect(app.message, isNull);
  });

  test('a response closes a sheet and opens the browser', () async {
    server.on('GET /sheet', '<screen title="Sheet"><button id="go" post="/connect"/></screen>');
    final app = await start('<button id="open" get="/sheet" open="sheet"/>');
    for (final (address, expected) in [
      ('https://a.test/x?y=1', ['https://a.test/x?y=1']),
      ('/file.pdf', ['http://shop.test/file.pdf']),
      ('tel:1', <String>[]),
      ('javascript:alert(1)', <String>[]),
    ]) {
      server.on(
        'POST /connect',
        '',
        status: 204,
        headers: {'nav-close': 'sheet', 'nav-open': 'browser $address'},
      );
      opened.clear();
      await tap(app, 'open');
      await tap(app, 'go');
      expect(opened, expected);
      expect(app.single?.presented, isNull);
      expect(app.visibleScreen?.title, 'Home');
    }
  });
}
