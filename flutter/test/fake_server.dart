import 'dart:convert';

import 'package:hyper_native/src/core/transport.dart';

/// Answers from a table, and remembers what it was asked.
class FakeServer implements Transport {
  final _answers = <String, (int, Map<String, String>, String)>{};
  final requests = <String>[];

  /// The `Authorization` header of each request.
  final tokens = <String?>[];

  /// Anything it refuses gets a 401 that leads to signing in.
  bool Function(String? authorization)? accepts;

  /// Each runs once, while the answer to its request is on its way.
  final during = <String, Future<void> Function()>{};

  void on(String request, String xml, {int status = 200, Map<String, String> headers = const {}}) =>
      _answers[request] = (status, headers, xml);

  @override
  Future<Response> send(Request request) async {
    final Request(:method, :url, :body) = request;
    final key = '$method ${url.path}${url.hasQuery ? '?${url.query}' : ''}';
    requests.add(body == null || body.isEmpty ? key : '$key $body');
    final token = request.headers['Authorization'];
    tokens.add(token);
    final isRefused = accepts?.call(token) == false && key != 'GET /sign-in';
    final (status, headers, xml) = isRefused
        ? (401, const <String, String>{}, '<app href="/sign-in"/>')
        : _answers[key] ?? (404, const <String, String>{}, '');
    await during.remove(key)?.call();
    return Response(status, url, {
      ...headers,
      if (xml.isNotEmpty) 'content-type': 'application/vnd.hyper+xml; charset=utf-8',
    }, utf8.encode(xml.trim()));
  }
}
