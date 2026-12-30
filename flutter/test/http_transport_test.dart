import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';

/// Against a real server. The same as in HttpTransportTest.kt and HTTPTransportTests.swift.
void main() {
  final requests = <String>[];
  late HttpServer server;
  late String base;
  late HttpTransport transport;

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    transport = HttpTransport(cookies: CookieJar());
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      final HttpRequest(:method, :uri, :headers, :response) = request;
      requests.add(
        '$method ${uri.path} $body [${headers.value('cookie')}] [${headers.value('authorization')}]',
      );
      void redirect(int status, String location) => response
        ..statusCode = status
        ..headers.set('location', location);
      switch (uri.path) {
        case '/in':
          redirect(303, '/me');
          response.headers
            ..add('set-cookie', 'a=1; Path=/; Expires=Wed, 21 Oct 2099 07:28:00 GMT')
            ..add('set-cookie', 'a=2; Path=/');
        case '/moved':
          redirect(307, '$base/me');
        case '/away':
          redirect(302, 'http://localhost:${server.port}/stolen');
        case '/loop':
          redirect(302, '/loop');
      }
      response.write('ok');
      await response.close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<Response> send(String method, String path, [String? body]) =>
      transport.send(Request(method, Uri.parse('$base$path'), {'Authorization': 'Bearer t'}, body));

  test('a redirect keeps its cookies and the token', () async {
    final response = await send('POST', '/in', 'name=x');
    expect('${response.url}', '$base/me');
    expect(requests, ['POST /in name=x [null] [Bearer t]', 'GET /me  [a=2] [Bearer t]']);
    await send('PUT', '/moved', 'b=1');
    expect(requests.last, 'PUT /me b=1 [a=2] [Bearer t]');
  });

  test('another server is never asked', () async {
    await expectLater(send('GET', '/away'), throwsA(isA<RedirectException>()));
    expect(requests, hasLength(1));
  });

  test('redirects end', () => expectLater(send('GET', '/loop'), throwsA(isA<RedirectException>())));

  test('it sends files, and tells how much has been sent', () async {
    final progress = <double>[];
    final url = Uri.parse('$base/me');
    final bytes = List.filled(300000, 97);
    await transport.send(Request('POST', url, {}, null, bytes: bytes, onProgress: progress.add));
    expect(requests.single, 'POST /me ${'a' * 300000} [null] [null]');
    expect(progress.length, greaterThan(1));
    expect(progress.last, 1);
  });
}
