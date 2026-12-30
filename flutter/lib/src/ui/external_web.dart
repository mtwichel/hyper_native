import 'dart:async';
import 'dart:js_interop';

import '../core/message.dart';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Window? open(String url, String target, [String features]);
  external _Location get location;
  external _Document get document;
  external void addEventListener(String type, JSFunction listener, bool isEarly);
  external void removeEventListener(String type, JSFunction listener, bool isEarly);
}

extension type _Location(JSObject _) implements JSObject {
  external set href(String url);
}

extension type _Document(JSObject _) implements JSObject {
  external bool get hidden;
}

/// Opens an address outside the app. Returns what to tell the user if that may not have worked.
Future<Message?> openOutside(Uri url) async {
  if (url.isScheme('http') || url.isScheme('https')) {
    _window.open('$url', '_blank', 'noopener');
    return null;
  }
  // A page can't ask whether an app took it, but can see that the user went there.
  var hasLeft = false;
  final leave = ((JSAny? _) => hasLeft = true).toJS;
  const signs = ['blur', 'pagehide', 'visibilitychange'];
  for (final sign in signs) {
    _window.addEventListener(sign, leave, true);
  }
  _window.location.href = '$url';
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  for (final sign in signs) {
    _window.removeEventListener(sign, leave, true);
  }
  if (hasLeft || _window.document.hidden) return null;
  return Message('If nothing opened, no app on this device can open this.');
}
