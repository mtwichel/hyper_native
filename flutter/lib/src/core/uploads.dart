import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'element.dart';
import 'files.dart';

/// One file for a storage service, at an address that the app's own server made for it.
typedef Upload = ({Uri url, Map<String, String> headers, String reference});

/// Sends a file with PUT, and returns the status. It must send no cookies and no token.
typedef Uploader =
    Future<int> Function(Upload upload, PickedFile file, void Function(double sent) onProgress);

class UploadException implements Exception {
  UploadException(this.cause);
  final Object cause;

  @override
  String toString() => 'Not uploaded: $cause';
}

/// Knows nothing of the app's server, and follows no redirect, since the address is for one place.
Future<int> uploadFile(Upload upload, PickedFile file, void Function(double sent) onProgress) async {
  final client = http.Client();
  try {
    final outgoing = http.StreamedRequest('PUT', upload.url)
      ..followRedirects = false
      ..headers.addAll(upload.headers);
    final response = await sendBytes(client, outgoing, await file.read(), onProgress);
    return response.statusCode;
  } finally {
    client.close();
  }
}

/// A large body may take long, but not without any progress.
Future<http.StreamedResponse> sendBytes(
  http.Client client,
  http.StreamedRequest outgoing,
  List<int> bytes,
  void Function(double sent)? onProgress,
) async {
  const size = 65536;
  outgoing.contentLength = bytes.length;
  final stalled = Completer<http.StreamedResponse>();
  Timer? timer;
  void wait() {
    timer?.cancel();
    timer = Timer(const Duration(seconds: 60), () => stalled.completeError(TimeoutException('Stalled')));
  }

  Stream<List<int>> chunks() async* {
    for (var start = 0; start < bytes.length; start += size) {
      final end = min(start + size, bytes.length);
      yield bytes.sublist(start, end);
      wait();
      onProgress?.call(end / bytes.length);
    }
  }

  wait();
  // An error of the connection is also one of the response.
  unawaited(outgoing.sink.addStream(chunks()).then((_) => outgoing.sink.close()).catchError((_) {}));
  try {
    return await Future.any([client.send(outgoing), stalled.future]);
  } finally {
    timer?.cancel();
  }
}

/// What an `<upload>` asks for. The user's cookies and token are for the app's own server alone.
Upload parseUpload(Element root, Uri base, String type) {
  final address = Uri.tryParse(root['url'] ?? '');
  final reference = root['ref'];
  if (address == null || '$address'.isEmpty || reference == null) {
    throw UploadException('An <upload> needs a url and a ref');
  }
  final url = base.resolveUri(address);
  final isSafe = url.isScheme('https') || (url.isScheme('http') && base.isScheme('http'));
  if (!isSafe || url.host.isEmpty) throw UploadException('Not a safe address: $url');
  final headers = {
    for (final header in root.children)
      if (header.tag == 'header')
        if (header['name'] case final name?
            when !const {'cookie', 'authorization'}.contains(name.toLowerCase()))
          name: header['value'] ?? '',
  };
  if (!headers.keys.any((name) => name.toLowerCase() == 'content-type')) headers['Content-Type'] = type;
  return (url: url, headers: headers, reference: reference);
}
