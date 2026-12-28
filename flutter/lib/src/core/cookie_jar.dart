import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Where a [CookieJar] keeps cookies between runs of the app.
abstract interface class CookieStorage {
  Future<String?> read();
  Future<void> write(String cookies);
}

/// The app's own preferences, which other apps can't read. A backup of the phone may hold them: for
/// more protection, write a [CookieStorage] that uses the keychain.
class PreferencesCookieStorage implements CookieStorage {
  static const _key = 'hyper_native.cookies';
  final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read() => _preferences.getString(_key);

  @override
  Future<void> write(String cookies) => _preferences.setString(_key, cookies);
}

/// Keeps cookies as a browser does (RFC 6265). Those with a `Max-Age` or `Expires` also go to
/// [storage], and are there again the next time the app starts.
class CookieJar {
  CookieJar({this.storage, this.now = DateTime.now});

  /// The app's own jar.
  static final shared = CookieJar(storage: PreferencesCookieStorage());

  final CookieStorage? storage;

  /// Tests replace it.
  final DateTime Function() now;
  final List<_Cookie> _cookies = [];
  late final Future<void> _loaded = _load();
  Future<void> _lastWrite = Future.value();

  Future<void> _load() async {
    try {
      final saved = jsonDecode(await storage?.read() ?? '[]');
      if (saved is List) _cookies.addAll(saved.map(_Cookie.fromJson).nonNulls);
    } on Exception {
      // As if there were none. The user signs in again.
    }
  }

  /// The `Cookie` header for a request, or null if there is nothing to send.
  Future<String?> header(Uri url) async {
    await _loaded;
    _removeExpired();
    final path = url.path.isEmpty ? '/' : url.path;
    final host = url.host.toLowerCase();
    final sent = [
      for (final cookie in _cookies)
        if (host == cookie.domain || (!cookie.isHostOnly && _isUnder(host, cookie.domain)))
          if ((!cookie.isSecure || url.isScheme('https')) && _covers(cookie.path, path)) cookie,
    ];
    if (sent.isEmpty) return null;
    // The most specific one first, and otherwise in the order they came.
    final order = {for (final (index, cookie) in sent.indexed) cookie: index};
    sent.sort((a, b) {
      final byPath = b.path.length.compareTo(a.path.length);
      return byPath != 0 ? byPath : order[a]!.compareTo(order[b]!);
    });
    return sent.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
  }

  /// Takes in the `Set-Cookie` headers of a response from [url].
  Future<void> store(List<String> headers, Uri url) async {
    if (headers.isEmpty) return;
    await _loaded;
    for (final header in headers) {
      final cookie = _parse(header, url);
      if (cookie == null) continue;
      final old = _cookies.indexWhere(cookie.replaces);
      if (old < 0) {
        _cookies.add(cookie);
      } else {
        _cookies[old] = cookie;
      }
    }
    _removeExpired();
    await _save();
  }

  /// Forgets every cookie, for every server.
  Future<void> clear() async {
    await _loaded;
    _cookies.clear();
    await _save();
  }

  void _removeExpired() {
    final time = now().millisecondsSinceEpoch;
    _cookies.removeWhere((cookie) => cookie.expires != null && cookie.expires! <= time);
  }

  Future<void> _save() {
    final saved = jsonEncode([
      for (final cookie in _cookies)
        if (cookie.expires != null) cookie.toJson(),
    ]);
    // One after the other, so an older list never ends up last.
    return _lastWrite = _lastWrite.then((_) async {
      try {
        await storage?.write(saved);
      } on Exception {
        // They still count until the process ends.
      }
    });
  }

  _Cookie? _parse(String header, Uri url) {
    final [first, ...rest] = header.split(';');
    final equals = first.indexOf('=');
    if (equals < 1) return null;
    final name = first.substring(0, equals).trim();
    if (name.isEmpty) return null;
    final attributes = <String, String>{};
    for (final part in rest) {
      final [key, ...value] = part.split('=');
      attributes[key.trim().toLowerCase()] = value.join('=').trim();
    }

    final host = url.host.toLowerCase();
    final domain = (attributes['domain'] ?? '').replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    // A server can't set a cookie for another one.
    if (domain.isNotEmpty && domain != host && !_isUnder(host, domain)) return null;
    final isSecure = attributes.containsKey('secure');
    if (isSecure && !url.isScheme('https')) return null;

    final maxAge = int.tryParse(attributes['max-age'] ?? '');
    final expires = switch (maxAge) {
      null => _parseDate(attributes['expires'] ?? ''),
      <= 0 => 0,
      // At most 400 days, as in browsers.
      _ => now().add(Duration(seconds: maxAge > 34560000 ? 34560000 : maxAge)).millisecondsSinceEpoch,
    };
    final folder = url.path.contains('/') ? url.path.substring(0, url.path.lastIndexOf('/')) : '';
    final path = attributes['path'] ?? '';
    return _Cookie(
      name: name,
      value: first.substring(equals + 1).trim(),
      domain: domain.isEmpty ? host : domain,
      isHostOnly: domain.isEmpty,
      path: path.startsWith('/')
          ? path
          : folder.isEmpty
          ? '/'
          : folder,
      isSecure: isSecure,
      expires: expires,
    );
  }

  static bool _isUnder(String host, String domain) =>
      host.endsWith('.$domain') && host.contains(RegExp('[a-z]')) && !host.contains(':');

  static bool _covers(String cookie, String path) =>
      path == cookie || path.startsWith(cookie.endsWith('/') ? cookie : '$cookie/');

  static final _date = RegExp(r'(\d{1,2})[ -]([A-Za-z]{3})[a-z]*[ -](\d{2,4}) (\d{1,2}):(\d{2}):(\d{2})');

  /// Such as `Wed, 21 Oct 2026 07:28:00 GMT`.
  static int? _parseDate(String text) {
    final match = _date.firstMatch(text);
    if (match == null) return null;
    final month = 'janfebmaraprmayjunjulaugsepoctnovdec'.indexOf(match[2]!.toLowerCase());
    if (month < 0 || month % 3 != 0) return null;
    int number(int group) => int.parse(match[group]!);
    final year = switch (number(3)) {
      final year && >= 100 => year,
      final year && < 70 => 2000 + year,
      final year => 1900 + year,
    };
    return DateTime.utc(
      year,
      month ~/ 3 + 1,
      number(1),
      number(4),
      number(5),
      number(6),
    ).millisecondsSinceEpoch;
  }
}

class _Cookie {
  _Cookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.isHostOnly,
    required this.path,
    required this.isSecure,
    required this.expires,
  });

  final String name;
  final String value;
  final String domain;

  /// Whether only [domain] itself gets it, and not what is under it.
  final bool isHostOnly;
  final String path;
  final bool isSecure;

  /// Milliseconds since 1970. Null for as long as the process lives.
  final int? expires;

  bool replaces(_Cookie other) => name == other.name && domain == other.domain && path == other.path;

  Map<String, Object?> toJson() => {
    'name': name,
    'value': value,
    'domain': domain,
    'hostOnly': isHostOnly,
    'path': path,
    'secure': isSecure,
    'expires': expires,
  };

  /// Null if another version of the app wrote it differently.
  static _Cookie? fromJson(Object? json) => switch (json) {
    {
      'name': final String name,
      'value': final String value,
      'domain': final String domain,
      'hostOnly': final bool isHostOnly,
      'path': final String path,
      'secure': final bool isSecure,
      'expires': final int expires,
    } =>
      _Cookie(
        name: name,
        value: value,
        domain: domain,
        isHostOnly: isHostOnly,
        path: path,
        isSecure: isSecure,
        expires: expires,
      ),
    _ => null,
  };
}
