import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'cookie_jar.dart';

class Request {
  Request(this.method, this.url, this.headers, this.body, {this.bytes, this.onProgress});
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;

  /// The body, if it has files.
  final List<int>? bytes;

  /// Gets how much of [bytes] has been sent, from 0 to 1. In a browser, that can't be known.
  final void Function(double sent)? onProgress;

  Request copyWith({Uri? url, Map<String, String>? headers}) =>
      Request(method, url ?? this.url, headers ?? this.headers, body, bytes: bytes, onProgress: onProgress);
}

/// [headers] has lowercase names. [url] is the last one, after any redirects.
class Response {
  Response(this.status, this.url, this.headers, this.body);
  final int status;
  final Uri url;
  final Map<String, String> headers;
  final List<int> body;

  /// The strings in a header such as `"orders", "bag"`.
  Set<String> quotedList(String header) => {
    for (final part in (headers[header] ?? '').split(','))
      if (part.trim().replaceAll('"', '') case final value when value.isNotEmpty) value,
  };
}

/// How requests reach the server. Tests replace it.
abstract interface class Transport {
  Future<Response> send(Request request);
}

/// There was no answer at all.
class UnreachableException implements Exception {
  UnreachableException(this.cause);
  final Object cause;

  @override
  String toString() => 'Unreachable: $cause';
}

/// A redirect that is not followed.
class RedirectException implements Exception {
  RedirectException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Sends real requests, and keeps cookies in [cookies], or in [CookieJar.shared]. On the web, the
/// browser does all this itself.
class HttpTransport implements Transport {
  HttpTransport({CookieJar? cookies}) : _cookies = cookies ?? CookieJar.shared;

  static const _maxRedirects = 10;
  static const _chunk = 65536;
  final CookieJar _cookies;
  final _client = http.Client();

  @override
  Future<Response> send(Request request) async {
    if (kIsWeb) {
      // With this header, a browser leaves its own cache out of it.
      final headers = {'If-None-Match': '""', ...request.headers};
      return (await _sendOnce(request.copyWith(headers: headers))).$1;
    }
    var next = request;
    // Redirects are followed here, since each step may set cookies and must stay on this server.
    for (var i = 0; i < _maxRedirects; i++) {
      final cookie = await _cookies.header(next.url);
      final (response, setCookies) = await _sendOnce(
        next.copyWith(headers: {...next.headers, 'Cookie': ?cookie}),
      );
      await _cookies.store(setCookies, next.url);
      final status = response.status;
      final location = Uri.tryParse(response.headers['location'] ?? '');
      if (!const {301, 302, 303, 307, 308}.contains(status) || location == null || '$location'.isEmpty) {
        return response;
      }

      final url = next.url.resolveUri(location);
      if (!url.hasSameOrigin(next.url)) throw RedirectException('Redirected to another server: ${url.host}');
      final becomesGet = status == 303 || (status < 303 && next.method == 'POST');
      next = becomesGet
          ? Request('GET', url, {...next.headers}..remove('Content-Type'), null)
          : next.copyWith(url: url);
    }
    throw RedirectException('Too many redirects');
  }

  Future<(Response, List<String>)> _sendOnce(Request request) async {
    try {
      final response = await (request.bytes == null ? _sendText(request) : _sendFiles(request, request.bytes!));
      final url = response is http.BaseResponseWithUrl
          ? (response as http.BaseResponseWithUrl).url
          : request.url;
      final body = await response.stream.toBytes().timeout(const Duration(seconds: 20));
      final setCookies = response.headersSplitValues['set-cookie'] ?? const [];
      return (Response(response.statusCode, url, response.headers, body), setCookies);
    } on Exception catch (error) {
      throw UnreachableException(error);
    }
  }

  Future<http.StreamedResponse> _sendText(Request request) {
    final outgoing = http.Request(request.method, request.url)
      ..followRedirects = kIsWeb
      ..headers.addAll(request.headers);
    // As bytes, since a string body would add a charset to the content type.
    if (request.body case final body?) outgoing.bodyBytes = body.codeUnits;
    return _client.send(outgoing).timeout(const Duration(seconds: 20));
  }

  Future<http.StreamedResponse> _sendFiles(Request request, List<int> bytes) async {
    final outgoing = http.StreamedRequest(request.method, request.url)
      ..followRedirects = kIsWeb
      ..contentLength = bytes.length
      ..headers.addAll(request.headers);
    // A large file may take long, but not without any progress.
    final stalled = Completer<http.StreamedResponse>();
    Timer? timer;
    void wait() {
      timer?.cancel();
      timer = Timer(const Duration(seconds: 60), () => stalled.completeError(TimeoutException('Stalled')));
    }

    Stream<List<int>> chunks() async* {
      for (var start = 0; start < bytes.length; start += _chunk) {
        final end = min(start + _chunk, bytes.length);
        yield bytes.sublist(start, end);
        wait();
        if (!kIsWeb) request.onProgress?.call(end / bytes.length);
      }
    }

    wait();
    // An error of the connection is also one of the response.
    unawaited(outgoing.sink.addStream(chunks()).then((_) => outgoing.sink.close()).catchError((_) {}));
    try {
      return await Future.any([_client.send(outgoing), stalled.future]);
    } finally {
      timer?.cancel();
    }
  }
}

extension Origin on Uri {
  /// Another origin is another server, which must not get this one's cookies and tokens.
  bool hasSameOrigin(Uri other) => scheme == other.scheme && host == other.host && port == other.port;
}

String encodeForm(List<(String, String)> fields) => [
  for (final (name, value) in fields) '${Uri.encodeQueryComponent(name)}=${Uri.encodeQueryComponent(value)}',
].join('&');
