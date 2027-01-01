import 'package:flutter/foundation.dart';

import 'transport.dart';

/// What the controls in a `HyperPreview` would have sent, in order.
class SentRequests extends ChangeNotifier {
  final List<String> _requests = [];

  /// Such as `GET /menu?page=2` and `POST /bag size=large&milk=oat`. A form with files has only its address.
  List<String> get requests => List.unmodifiable(_requests);

  void _add(Request request) {
    final Request(:method, :url, :body) = request;
    final address = '${url.path}${url.hasQuery ? '?${url.query}' : ''}';
    _requests.add('$method $address${body == null || body.isEmpty ? '' : ' $body'}');
    notifyListeners();
  }
}

/// Answers every request with nothing, which changes nothing.
class NoServer implements Transport {
  NoServer(this._sent);
  final SentRequests _sent;

  @override
  Future<Response> send(Request request) async {
    _sent._add(request);
    return Response(204, request.url, const {}, const []);
  }
}
