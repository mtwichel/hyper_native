import 'dart:convert';

import 'package:hyper_native/src/core/transport.dart';

/// Answers from a table, and remembers what it was asked.
class FakeServer implements Transport {
  final _answers = <String, (int, Map<String, String>, String)>{};
  final requests = <String>[];

  void on(String request, String xml, {int status = 200, Map<String, String> headers = const {}}) =>
      _answers[request] = (status, headers, xml);

  @override
  Future<Response> send(Request request) async {
    final Request(:method, :url, :body) = request;
    final key = '$method ${url.path}${url.hasQuery ? '?${url.query}' : ''}';
    requests.add(body == null || body.isEmpty ? key : '$key $body');
    final (status, headers, xml) = _answers[key] ?? (404, const <String, String>{}, '');
    return Response(status, url, {
      ...headers,
      if (xml.isNotEmpty) 'content-type': 'application/vnd.hyper+xml; charset=utf-8',
    }, utf8.encode(xml.trim()));
  }
}
