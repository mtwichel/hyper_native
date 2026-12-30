import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import '../core/sign_in.dart';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Location get location;
  external _History get history;
  external _Storage get sessionStorage;
  external void addEventListener(String type, JSFunction listener);
}

extension type _Location(JSObject _) implements JSObject {
  external String get href;
  external void assign(String url);
}

extension type _History(JSObject _) implements JSObject {
  external void replaceState(JSAny? state, String title, String url);
}

extension type _Storage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

extension type _PageEvent(JSObject _) implements JSObject {
  external bool get persisted;
}

/// Takes the whole page to another one for signing in. The result comes when this page is back.
class SignInPage {
  SignInPage({required String? scheme, required this.save}) {
    saved = _window.sessionStorage.getItem(_key);
    if (saved == null) return;
    _window.sessionStorage.removeItem(_key);
    final callback = switch (jsonDecode(saved!)) {
      {'callback': final String callback} => Uri.parse(callback),
      _ => null,
    };
    final here = _window.location.href;
    if (callback?.path != Uri.parse(here).path) return;
    _result = SignInReturned(here);
    // It works only once, and nobody should share or bookmark it.
    _window.history.replaceState(null, '', '/');
  }

  static const _key = 'hyper_native sign-in';
  final String? Function() save;

  /// What the app saved when it left for the page, if this is the way back.
  String? saved;
  SignInResult _result = const SignInCancelled();

  /// Without an address, tells about the page that was open before this one loaded.
  Future<SignInResult> run(Uri? page) {
    if (page == null) return Future.value(_result);
    if (save() case final saved?) _window.sessionStorage.setItem(_key, saved);
    _window.location.assign('$page');
    // Only if the browser kept this page as it was, and the user goes back to it.
    final back = Completer<SignInResult>();
    void onShow(_PageEvent event) {
      if (!event.persisted || back.isCompleted) return;
      _window.sessionStorage.removeItem(_key);
      back.complete(const SignInCancelled());
    }

    _window.addEventListener('pageshow', onShow.toJS);
    return back.future;
  }
}
