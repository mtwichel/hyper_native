import 'dart:convert';

import 'package:hyper_native/src/core/cache_storage.dart';
import 'package:hyper_native/src/core/transport.dart';

/// Outlives an app, as files do.
class MemoryStorage implements CacheStorage {
  final files = <String, List<int>>{};

  @override
  Future<List<int>?> read(String file) async => files[file];
  @override
  void write(String file, List<int> data) => files[file] = data;
  @override
  void delete(List<String> files) => files.forEach(this.files.remove);
  @override
  void keepOnly(Set<String> files) => this.files.removeWhere((file, _) => !files.contains(file));
}

/// Answers from a table, and remembers what it was asked.
class FakeServer implements Transport {
  final _answers = <String, (int, Map<String, String>, String)>{};
  final requests = <String>[];

  /// Whether nothing gets through.
  bool isDown = false;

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
    if (isDown) throw UnreachableException('No connection');
    final Request(:method, :url, :body) = request;
    final key = '$method ${url.path}${url.hasQuery ? '?${url.query}' : ''}';
    requests.add(body == null || body.isEmpty ? key : '$key $body');
    final token = request.headers['Authorization'];
    tokens.add(token);
    final isRefused = accepts?.call(token) == false && key != 'GET /sign-in';
    final (status, headers, xml) = isRefused
        ? (401, const <String, String>{}, '<app href="/sign-in"/>')
        : _answers[key] ?? (404, const <String, String>{}, '');
    final etag = headers['etag'];
    if (etag != null && etag == request.headers['If-None-Match']) {
      requests.last += ' 304';
      await during.remove(key)?.call();
      return Response(304, url, headers, const []);
    }
    await during.remove(key)?.call();
    // Where a redirect led.
    return Response(status, url.resolve(headers['x-url'] ?? ''), {
      ...headers,
      if (xml.isNotEmpty) 'content-type': 'application/vnd.hyper+xml; charset=utf-8',
    }, utf8.encode(xml.trim()));
  }
}
