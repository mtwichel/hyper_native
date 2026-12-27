import 'package:http/http.dart' as http;

class Request {
  Request(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;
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

class HttpTransport implements Transport {
  final _client = http.Client();

  @override
  Future<Response> send(Request request) async {
    final outgoing = http.Request(request.method, request.url)..headers.addAll(request.headers);
    // As bytes, since a string body would add a charset to the content type.
    if (request.body case final body?) outgoing.bodyBytes = body.codeUnits;
    try {
      final response = await _client.send(outgoing).timeout(const Duration(seconds: 20));
      final url = response is http.BaseResponseWithUrl
          ? (response as http.BaseResponseWithUrl).url
          : request.url;
      final body = await response.stream.toBytes().timeout(const Duration(seconds: 20));
      return Response(response.statusCode, url, response.headers, body);
    } on Exception catch (error) {
      throw UnreachableException(error);
    }
  }
}

String encodeForm(List<(String, String)> fields) => [
  for (final (name, value) in fields) '${Uri.encodeQueryComponent(name)}=${Uri.encodeQueryComponent(value)}',
].join('&');
