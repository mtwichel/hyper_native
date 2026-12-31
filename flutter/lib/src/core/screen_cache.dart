import 'dart:convert';

import 'cache_storage.dart';
import 'server_theme.dart';
import 'transport.dart';

/// How a [Copy] may be used now.
enum Use { fresh, whileRevalidating, onError }

/// A screen or shell that the server allowed the app to keep.
class Copy {
  Copy({
    required this.key,
    required this.url,
    required this.file,
    required this.size,
    required this.etag,
    required this.groups,
    required this.times,
    required this.madeAt,
    required this.usedAt,
  });

  /// Throws if another version of the app wrote it differently.
  Copy.fromJson(Map<String, Object?> json)
    : key = json['key']! as String,
      url = Uri.parse(json['url']! as String),
      file = json['file']! as String,
      size = json['size']! as int,
      etag = json['etag'] as String?,
      groups = (json['groups']! as List).cast<String>().toSet(),
      times = CacheTimes(json['maxAge']! as int, json['whileRevalidating']! as int, json['onError']! as int),
      madeAt = DateTime.fromMillisecondsSinceEpoch(json['madeAt']! as int),
      usedAt = DateTime.fromMillisecondsSinceEpoch(json['usedAt']! as int);

  /// Its kind, `app` or `screen`, and its URL.
  final String key;
  final Uri url;

  /// The file with the markup.
  final String file;
  final int size;
  final String? etag;
  final Set<String> groups;
  final CacheTimes times;

  /// When the server made the answer.
  final DateTime madeAt;
  DateTime usedAt;

  Map<String, Object?> toJson() => {
    'key': key,
    'url': '$url',
    'file': file,
    'size': size,
    'etag': etag,
    'groups': [...groups],
    'maxAge': times.maxAge,
    'whileRevalidating': times.whileRevalidating,
    'onError': times.onError,
    'madeAt': madeAt.millisecondsSinceEpoch,
    'usedAt': usedAt.millisecondsSinceEpoch,
  };

  /// Null if only its `ETag` is of any use.
  Use? use(DateTime now) {
    final age = now.difference(madeAt);
    if (age < Duration(seconds: times.maxAge)) return Use.fresh;
    if (age < Duration(seconds: times.maxAge + times.whileRevalidating)) return Use.whileRevalidating;
    return canCover(now) ? Use.onError : null;
  }

  /// Whether it may be shown when the server can't be reached.
  bool canCover(DateTime now) => now.difference(madeAt) < Duration(seconds: times.maxAge + times.onError);

  /// Also when the clock was moved back to before the copy was made.
  bool isOver(DateTime now) => now.isBefore(madeAt) || use(now) == null;
}

/// What `Cache-Control` allows, in seconds.
class CacheTimes {
  const CacheTimes(this.maxAge, this.whileRevalidating, this.onError);
  final int maxAge;
  final int whileRevalidating;
  final int onError;

  /// Null if the answer may not be kept.
  static CacheTimes? parse(String header) {
    final values = <String, String>{};
    for (final part in header.split(',')) {
      final [name, ...value] = part.split('=');
      values[name.trim().toLowerCase()] = value.join('=').replaceAll('"', '').trim();
    }
    int seconds(String name) {
      final value = int.tryParse(values[name] ?? '') ?? 0;
      return value < 0 ? 0 : value;
    }

    final mayBeStale = !values.containsKey('must-revalidate');
    final times = CacheTimes(
      seconds('max-age'),
      mayBeStale ? seconds('stale-while-revalidate') : 0,
      mayBeStale ? seconds('stale-if-error') : 0,
    );
    final isAllowed = !values.containsKey('no-store') && !values.containsKey('no-cache');
    return isAllowed && times.maxAge + times.whileRevalidating + times.onError > 0 ? times : null;
  }
}

typedef Found = ({Copy copy, List<int> data});

/// The rules for "The on-device cache" in docs/protocol.md that are about keeping copies.
/// `HyperApp` has those about showing them.
class ScreenCache {
  ScreenCache(this._storage, {this._limit = 20000000, this.now = DateTime.now});

  /// The one for an app's server, which all its views use.
  factory ScreenCache.shared(Uri home) =>
      _shared[home] ??= ScreenCache(deviceStorage(Uri.encodeComponent('$home')));

  static final _shared = <Uri, ScreenCache>{};
  static const _indexFile = 'index.json';

  /// Not a copy: it has no times, and stays when the copies are cleared.
  static const _themeFile = 'theme.json';

  final CacheStorage _storage;
  final int _limit;
  final DateTime Function() now;

  bool _isOpen = false;
  String _reader = '';
  Map<String, Copy> _copies = {};
  bool _hasToken = false;

  /// Whether any copy was made with a token.
  bool get hasToken => _hasToken;

  /// Counts what makes copies out of date, so that an answer from before is not kept.
  int get clock => _clock;
  int _clock = 0;
  int _clearedAt = 0;
  final Map<String, int> _changed = {};

  /// Never the name of an earlier file, which may still have to be deleted.
  int _files = DateTime.now().microsecondsSinceEpoch;

  /// Reads what earlier runs kept.
  Future<void> open(String reader) async {
    if (!_isOpen) {
      final data = await _storage.read(_indexFile);
      // Another view may have been first.
      if (!_isOpen) {
        _isOpen = true;
        if (data != null) _read(data);
        _storage.keepOnly({_indexFile, _themeFile, for (final copy in _copies.values) copy.file});
      }
    }
    keepFor(reader);
    _remove((copy) => copy.isOver(now()));
  }

  Future<SavedTheme?> theme() async {
    final data = await _storage.read(_themeFile);
    return data == null ? null : SavedTheme.decode(data);
  }

  void keepTheme(SavedTheme? theme) =>
      theme == null ? _storage.delete([_themeFile]) : _storage.write(_themeFile, theme.encode());

  /// Forgets everything made for another [reader]: other components, or another time zone or language.
  void keepFor(String reader) {
    if (_reader == reader) return;
    _reader = reader;
    clear();
  }

  String _key(String kind, Uri url) => '$kind ${url.removeFragment()}';

  bool contains(String kind, Uri url) => _copies.containsKey(_key(kind, url));

  Future<Found?> find(String kind, Uri url) async {
    final key = _key(kind, url);
    final copy = _copies[key];
    if (copy == null || copy.isOver(now())) return null;
    copy.usedAt = now();
    final data = await _storage.read(copy.file);
    if (data == null) _remove((each) => each.file == copy.file);
    // It may have gone in the meantime.
    return data != null && _copies[key]?.file == copy.file ? (copy: copy, data: data) : null;
  }

  /// Keeps an answer if it may be kept. [since] is the [clock] when the request was sent.
  void store(String kind, Uri asked, Response response, {required int since, required bool withToken}) {
    final key = _key(kind, response.url);
    final askedKey = _key(kind, asked);
    _remove((copy) => copy.key == key || copy.key == askedKey);
    final groups = response.quotedList('cache-groups');
    final times = CacheTimes.parse(response.headers['cache-control'] ?? '');
    final size = response.body.length;
    if (times == null || (response.headers['vary'] ?? '').contains('*') || size > _limit) return;
    if (!_isUnchanged(response.url, groups, since)) return;

    final copy = _copies[key] = Copy(
      key: key,
      url: response.url,
      file: '${++_files}.xml',
      size: size,
      etag: response.headers['etag'],
      groups: groups,
      times: times,
      madeAt: _madeAt(response),
      usedAt: now(),
    );
    _hasToken = _hasToken || withToken;
    _storage.write(copy.file, response.body);
    var total = _copies.values.fold(0, (sum, copy) => sum + copy.size);
    final dropped = <String>{};
    for (final old in _copies.values.toList()..sort((a, b) => a.usedAt.compareTo(b.usedAt))) {
      if (total <= _limit) break;
      if (old.key == key) continue;
      dropped.add(old.key);
      total -= old.size;
    }
    dropped.isEmpty ? _save() : _remove((copy) => dropped.contains(copy.key));
  }

  /// The copy after a 304, which makes it new again.
  Copy confirm(Copy copy, Response response, {required int since}) {
    final header = response.headers['cache-control'];
    final times = header == null ? copy.times : CacheTimes.parse(header);
    final confirmed = Copy(
      key: copy.key,
      url: copy.url,
      file: copy.file,
      size: copy.size,
      etag: copy.etag,
      groups: response.headers.containsKey('cache-groups')
          ? response.quotedList('cache-groups')
          : copy.groups,
      times: times ?? copy.times,
      madeAt: _madeAt(response),
      usedAt: copy.usedAt,
    );
    if (_copies[copy.key]?.file == copy.file) {
      if (times != null && _isUnchanged(copy.url, confirmed.groups, since)) {
        _copies[copy.key] = confirmed;
        _save();
      } else {
        _remove((each) => each.key == copy.key);
      }
    }
    return confirmed;
  }

  DateTime _madeAt(Response response) {
    final age = int.tryParse(response.headers['age']?.trim() ?? '') ?? 0;
    return now().subtract(Duration(seconds: age < 0 ? 0 : age));
  }

  bool _isUnchanged(Uri url, Set<String> groups, int since) =>
      _clearedAt <= since &&
      (_changed[_key('url', url)] ?? 0) <= since &&
      groups.every((group) => (_changed['group $group'] ?? 0) <= since);

  /// After a successful change that was sent to [url].
  void invalidate(Set<String> groups, Uri url) {
    _clock++;
    final place = _key('url', url);
    _changed[place] = _clock;
    for (final group in groups) {
      _changed['group $group'] = _clock;
    }
    _remove((copy) => copy.groups.any(groups.contains) || _key('url', copy.url) == place);
  }

  void delete(String kind, Uri url) => _remove((copy) => copy.key == _key(kind, url));

  /// Forgets everything, such as when someone else may be signed in.
  void clear() {
    _clearedAt = ++_clock;
    _changed.clear();
    _copies = {};
    _hasToken = false;
    _save();
    _storage.keepOnly({_indexFile, _themeFile});
  }

  void _remove(bool Function(Copy) isGone) {
    final gone = _copies.values.where(isGone).toList();
    if (gone.isEmpty) return;
    for (final copy in gone) {
      _copies.remove(copy.key);
    }
    // In this order, the index never names a file that has gone.
    _save();
    _storage.delete([for (final copy in gone) copy.file]);
  }

  void _save() {
    final index = {
      'reader': _reader,
      'hasToken': _hasToken,
      'copies': [for (final copy in _copies.values) copy.toJson()],
    };
    _storage.write(_indexFile, utf8.encode(jsonEncode(index)));
  }

  /// One that can't be read is as good as none.
  void _read(List<int> data) {
    try {
      final index = jsonDecode(utf8.decode(data)) as Map<String, Object?>;
      final copies = [
        for (final copy in index['copies']! as List) Copy.fromJson(copy as Map<String, Object?>),
      ];
      final reader = index['reader']! as String;
      _hasToken = index['hasToken']! as bool;
      _reader = reader;
      _copies = {for (final copy in copies) copy.key: copy};
      // ignore: avoid_catches_without_on_clauses, since a wrong type is an Error.
    } catch (_) {
      _hasToken = false;
    }
  }
}
