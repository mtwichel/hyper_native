import 'element.dart';

/// How signing in on a page ended.
sealed class SignInResult {
  const SignInResult();
}

/// The browser was sent back to this address.
class SignInReturned extends SignInResult {
  const SignInReturned(this.url);
  final String url;
}

class SignInCancelled extends SignInResult {
  const SignInCancelled();
}

/// The page could not be opened.
class SignInFailed extends SignInResult {
  const SignInFailed();
}

/// A page for signing in that is open now, outside the app.
class SignIn {
  const SignIn._(this.callback, this.state);

  /// What to ask the app's own server for afterwards.
  final Uri callback;

  /// From the address of the page. Whoever comes back has to know it.
  final String state;

  /// Null if the page or the callback is not one that may be used.
  static SignIn? of(Uri? page, Uri? callback) {
    if (page == null || !(page.isScheme('http') || page.isScheme('https'))) return null;
    return restored(callback, _states(page.query).firstOrNull);
  }

  static SignIn? restored(Uri? callback, Object? state) =>
      callback != null && state is String && state.isNotEmpty ? SignIn._(callback, state) : null;

  /// What to ask the server for. Null if it was not this sign-in that ended.
  Uri? answer(SignInResult result) {
    var query = 'cancelled=true';
    if (result case SignInReturned(:final url)) {
      final address = url.split('#').first;
      final start = address.indexOf('?');
      query = start < 0 ? '' : address.substring(start + 1);
      if (_states(query) case [final only] when only == state) {
      } else {
        return null;
      }
    }
    return Uri.tryParse('$callback${callback.hasQuery ? '&' : '?'}$query');
  }

  static List<String> _states(String query) {
    try {
      return Uri(query: query).queryParametersAll['state'] ?? const [];
    } on ArgumentError {
      return const [];
    } on FormatException {
      return const [];
    }
  }
}

extension SignInElement on Element {
  /// Whether it opens a page for signing in.
  bool get isSignIn => this['open'] == 'auth';
}
