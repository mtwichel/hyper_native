import 'dart:async';
import 'dart:js_interop';

import '../core/message.dart';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Window? open(String url, String target, [String features]);
  external set opener(JSAny? page);
  external _Location get location;
  external _Document get document;
  external _Navigator get navigator;
  external void addEventListener(String type, JSFunction listener, bool isEarly);
  external void removeEventListener(String type, JSFunction listener, bool isEarly);
}

extension type _Location(JSObject _) implements JSObject {
  external set href(String url);
}

extension type _Navigator(JSObject _) implements JSObject {
  @JS('share')
  external JSAny? get sharing;
  external JSPromise<JSAny?> share(_Shared shared);
}

extension type _Shared._(JSObject _) implements JSObject {
  external factory _Shared.text({String text});
  external factory _Shared.url({String url});
}

extension type _Document(JSObject _) implements JSObject {
  external bool get hidden;
}

/// Opens an address outside the app. Returns what to tell the user if that may not have worked.
Future<Message?> openOutside(Uri url) async {
  if (url.isScheme('http') || url.isScheme('https')) {
    // With "noopener" the browser would not say whether it blocked this, as it may some time after a tap.
    final page = _window.open('about:blank', '_blank');
    if (page == null) {
      return Message(
        'The browser blocked a new tab.',
        action: (label: 'Open', run: () => _window.open('$url', '_blank', 'noopener')),
      );
    }
    page.opener = null;
    page.location.href = '$url';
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

/// Opens the system's share sheet. False if this browser has none, or refuses it.
Future<bool> shareOutside(String text) async {
  final navigator = _window.navigator;
  if (navigator.sharing == null) return false;
  final isUrl = RegExp(r'^https?://\S+$').hasMatch(text);
  try {
    await navigator.share(isUrl ? _Shared.url(url: text) : _Shared.text(text: text)).toDart;
    return true;
  } on Object catch (error) {
    // The user changed their mind.
    return '$error'.contains('AbortError');
  }
}
