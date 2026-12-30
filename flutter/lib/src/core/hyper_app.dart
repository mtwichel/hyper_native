import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'control.dart';
import 'element.dart';
import 'files.dart';
import 'navigation.dart';
import 'options.dart';
import 'screen_cache.dart';
import 'swap.dart';
import 'transport.dart';
import 'uploads.dart';

const _mimeType = 'application/vnd.hyper+xml';

/// Answers that mean the server can't do its work now.
const _outages = {500, 502, 503, 504};

/// Returns the token to send as `Authorization: Bearer`, or null when nobody is signed in.
///
/// [isRejected] is true after a 401. Then get a new one, even if the old one looks valid.
typedef BearerToken = FutureOr<String?> Function(bool isRejected);

/// The whole app: its shell, every live screen, and the rules in docs/protocol.md for what a
/// response does to them.
///
/// Notifies when navigation changes. Each [Screen] notifies of its own changes.
class HyperApp extends ChangeNotifier {
  HyperApp({
    required this.home,
    required this.transport,
    required this.inputs,
    required List<String> catalogs,
    this.platform = 'android',
    this.openExternally,
    this.token,
    required this._cache,
    this.patience = const Duration(seconds: 5),
    this.uploader = uploadFile,
  }) : _catalogs = catalogs.join(', ');

  /// Sends files to a storage service.
  final Uploader uploader;

  /// What the server calls the files that were uploaded, until their form is saved.
  final _references = Expando<String>();

  final Uri home;
  final Transport transport;

  /// Maps each input's tag to the value it has when the server gave none.
  final Map<String, String Function(Element)> inputs;
  final String platform;
  final void Function(Uri)? openExternally;
  final BearerToken? token;
  final String _catalogs;
  final ScreenCache _cache;

  /// How long to wait for the server before a copy is shown instead.
  final Duration patience;
  final Set<Timer> _covers = {};

  /// Whether the last request had a token.
  bool _sentToken = false;

  /// Counts shells, and says which of them came from the cache.
  int _shellVersion = 0;
  int _copiedShell = -1;

  /// Where [single] started.
  Uri? _singleUrl;

  List<AppTab> tabs = const [];

  /// Set instead of [tabs] by an app that has none.
  Layer? single;
  String? shellError;
  String selectedTab = '';

  String? _saved;
  final Map<int, Timer> _delays = {};
  final Map<int, int> _changes = {};
  bool _isDisposed = false;

  /// How many changes the server has reported, and the latest one of each cache group.
  int _changeCount = 0;
  final Map<String, int> _changedGroups = {};

  /// The change that made everything out of date.
  int _expiry = 0;

  @override
  void dispose() {
    _isDisposed = true;
    for (final delay in [..._delays.values, ..._covers]) {
      delay.cancel();
    }
    super.dispose();
  }

  void _navigate(VoidCallback change) {
    change();
    if (!_isDisposed) notifyListeners();
  }

  void _log(String message) => debugPrint('HyperNative: $message');

  // What is live

  List<Layer> get _baseLayers => single == null ? [for (final tab in tabs) tab.layer] : [single!];
  Layer? get baseLayer => single ?? tabs.where((tab) => tab.id == selectedTab).firstOrNull?.layer;
  Iterable<Screen> get _liveScreens =>
      _baseLayers.expand((layer) => layer.stack).expand((layer) => layer.screens);
  Screen? get visibleScreen => baseLayer?.top.visibleScreen;

  /// Null once the screen has been closed.
  Layer? _layerOf(Screen screen) =>
      _baseLayers.expand((layer) => layer.stack).where((layer) => layer.screens.contains(screen)).firstOrNull;

  // Loading

  /// Pass what [save] returned before the system ended the app, to return to the same place.
  Future<void> start({String? restoring}) async {
    _saved = restoring ?? _saved;
    _navigate(() => shellError = null);
    await _cache.open(_catalogs);
    final found = await _copy('app', home);
    final use = found?.copy.use(_cache.now());
    if (found != null && (use == Use.fresh || use == Use.whileRevalidating) && _showShell(found)) {
      await Future.wait([_settle(), if (use != Use.fresh) _loadShell(found)]);
      return;
    }
    final cover = _afterPatience(found, () {
      if (_baseLayers.isEmpty && _coverShell(found)) unawaited(_settle());
    });
    try {
      await _loadShell(found);
    } finally {
      _cancel(cover);
    }
  }

  /// Fetches the shell. If a copy of it is showing already, the user keeps their place.
  Future<void> _loadShell(Found? found) async {
    // Whether what shows is a copy. If it is neither that nor nothing, someone has signed in or out.
    bool isCopy() => _shellVersion == _copiedShell && _baseLayers.isNotEmpty;
    final since = _cache.clock;
    try {
      final response = await _send('GET', home, kind: 'app', etag: found?.copy.etag);
      if (!isCopy() && _baseLayers.isNotEmpty) return;
      final Element root;
      if (response.status == 304 && found != null) {
        _cache.confirm(found.copy, response, since: since);
        root = Element.parse(found.data);
      } else {
        if (_outages.contains(response.status) && (isCopy() || _canCover(found))) throw _Outage();
        root = _document(response);
      }
      if (root.tag != 'app') throw ProtocolException('$home did not answer with an <app>.');
      if (response.status == 401) {
        _cache.clear();
        if (isCopy()) return await _replace(root, response);
      } else if (response.status >= 400) {
        _cache.delete('app', home);
      } else {
        if (response.status == 200) {
          _cache.store('app', home, response, since: since, withToken: _sentToken);
        }
        if (isCopy()) return await _update(root, response.url);
      }
      // With an error, it is not the app that was saved, but a way to sign in.
      _build(root, response.url, restoring: response.status < 400 ? _readSaved() : null);
      await _settle();
    } on Exception catch (error) {
      if (!isCopy() && _baseLayers.isNotEmpty) return;
      if (error is _Outage) {
        if (isCopy()) return;
        if (_coverShell(found)) return await _settle();
      } else {
        _cache.delete('app', home);
      }
      _navigate(() {
        tabs = const [];
        single = null;
        shellError = _describe(error);
      });
    }
  }

  bool _canCover(Found? found) => found?.copy.canCover(_cache.now()) ?? false;

  bool _coverShell(Found? found) => _canCover(found) && _showShell(found!);

  /// False if the copy can't be read.
  bool _showShell(Found found) {
    final root = _parse(found, 'app');
    if (root == null) return false;
    _build(root, found.copy.url, restoring: _readSaved());
    _copiedShell = _shellVersion;
    return true;
  }

  Element? _parse(Found found, String tag) {
    try {
      final root = Element.parse(found.data);
      return root.tag == tag ? root : null;
    } on ProtocolException {
      return null;
    }
  }

  /// Whether the first screen of a new shell is loading. That may not answer with yet another shell.
  bool _isReplaced = false;

  Future<void> _replace(Element shell, Response response) async {
    // Someone else may be signed in now.
    _cache.clear();
    _build(shell, response.url);
    _isReplaced = true;
    try {
      await _settle();
    } finally {
      _isReplaced = false;
    }
  }

  void _build(Element shell, Uri base, {_Json? restoring}) {
    _saved = null;
    _shellVersion++;
    Layer layer(Uri url, {String? tab, String? title}) {
      final layer = Layer(Screen(url, loadingTitle: title));
      final old = _list(restoring?['layers']).where((old) => old['tab'] == tab).firstOrNull;
      if (old != null) _restore(old, layer);
      return layer;
    }

    _navigate(() {
      final href = _singleUrl = _resolve(shell['href'], base);
      single = href == null ? null : layer(href);
      tabs = [
        for (final (id, url, element) in _tabsIn(shell, base))
          AppTab(id, url, element, layer(url, tab: id, title: element['title'])),
      ];
      final ids = [for (final tab in tabs) tab.id];
      final old = restoring?['tab'];
      selectedTab = ids.contains(old) ? '$old' : ids.firstOrNull ?? '';
    });
  }

  List<(String, Uri, Element)> _tabsIn(Element shell, Uri base) {
    final found = <(String, Uri, Element)>[];
    for (final element in shell.children) {
      if (element.tag != 'tab') continue;
      if ((element.id, _resolve(element['href'], base)) case (final id?, final url?)) {
        found.add((id, url, element));
      } else {
        _log('A <tab> needs an id and an href on this server.');
      }
    }
    return found;
  }

  /// Puts a newer shell in place of a copy. Tabs that are still there keep their stacks.
  Future<void> _update(Element shell, Uri base) async {
    final url = _resolve(shell['href'], base);
    if (url != _singleUrl) {
      _build(shell, base);
    } else if (url == null) {
      _navigate(() {
        tabs = [
          for (final (id, url, element) in _tabsIn(shell, base))
            if (tabs.where((tab) => tab.id == id && tab.url == url).firstOrNull case final tab?)
              tab..element = element
            else
              AppTab(id, url, element, Layer(Screen(url, loadingTitle: element['title']))),
        ];
        if (!tabs.any((tab) => tab.id == selectedTab)) selectedTab = tabs.firstOrNull?.id ?? '';
      });
    }
    await _settle();
  }

  // Copies

  /// What the cache has, unless the user it was for has gone.
  Future<Found?> _copy(String kind, Uri url) async {
    if (!_cache.contains(kind, url)) return null;
    if (_cache.hasToken && await _isTokenGone()) {
      _cache.clear();
      return null;
    }
    return _cache.find(kind, url);
  }

  Future<bool> _isTokenGone() async {
    try {
      // One that takes its time is being renewed, so there is a user.
      return await Future.value(token?.call(false)).timeout(const Duration(seconds: 1)) == null;
    } on Exception {
      return false;
    }
  }

  /// Runs once the server has had its time. Null if there is nothing to show instead.
  Timer? _afterPatience(Found? found, VoidCallback action) {
    if (!_canCover(found) || _isDisposed) return null;
    final timer = Timer(patience, action);
    _covers.add(timer);
    return timer;
  }

  void _cancel(Timer? cover) {
    cover?.cancel();
    _covers.remove(cover);
  }

  /// Loads the visible screen if it never was, or if a change made it out of date. Runs
  /// after everything that can reveal a screen.
  Future<void> _settle() async {
    final screen = visibleScreen;
    if (screen != null && (screen.phase == Phase.idle || screen.isStale)) await load(screen);
  }

  /// Pass how long the app was in the background. After a while, other people and devices have
  /// changed things that no response told this app about.
  Future<void> comeBack({required Duration after}) async {
    if (after >= const Duration(minutes: 1)) {
      _expiry = ++_changeCount;
      for (final screen in _liveScreens) {
        screen.isStale = true;
      }
    } else if (visibleScreen?.outdatedSince == null) {
      return;
    }
    await _settle();
  }

  /// Fetches a screen, keeping what it shows and what the user has typed meanwhile.
  Future<void> load(Screen screen) async {
    final load = ++screen.latestLoad;
    if (screen.content == null) screen.update(() => screen.phase = Phase.loading);

    // A copy is only for a screen with nothing to show. For others, its ETag may save a download.
    final found = await _copy('screen', screen.url);
    if (load != screen.latestLoad) return;
    final use = found?.copy.use(_cache.now());
    if (found != null && screen.content == null && (use == Use.fresh || use == Use.whileRevalidating)) {
      if (_displayCopy(found, screen) && use == Use.fresh) return _finish(screen);
    }
    final cover = _afterPatience(found, () {
      if (load == screen.latestLoad && screen.content == null) _displayOutdated(found, screen);
    });
    final start = _changeCount;
    final since = _cache.clock;
    try {
      final response = await _send('GET', screen.url, kind: 'screen', etag: found?.copy.etag);
      if (load != screen.latestLoad) return;
      if (response.status == 304 && found != null) {
        final copy = _cache.confirm(found.copy, response, since: since);
        final origin = ScreenOrigin(groups: copy.groups, madeAt: copy.madeAt, etag: copy.etag);
        screen.url = response.url;
        // What is on screen may be exactly this. Drawing it again would start everything in it anew.
        final isSame = screen.content != null && screen.origin.etag == copy.etag && screen.isUntouched;
        if (isSame && screen.drafts.isEmpty) {
          screen.update(() => _arrived(screen, origin, start));
        } else {
          _display(Element.parse(found.data), screen, origin, start, isLoad: true);
        }
        return await _finish(screen);
      }
      if (_outages.contains(response.status) && (screen.content != null || _canCover(found))) {
        throw _Outage();
      }
      final root = _document(response);
      if (root.tag == 'app' && !_isReplaced) {
        // An older screen may still be loading when the user has already signed in again.
        if (_layerOf(screen) != null) await _replace(root, response);
        return;
      }
      if (root.tag != 'screen') {
        throw ProtocolException('${screen.url} answered with <${root.tag}>, not a <screen>.');
      }
      if (response.status >= 400) {
        _cache.delete('screen', screen.url);
        if (screen.origin.isCopy) screen.content = null;
        if (screen.content != null) throw _HttpException('Status ${response.status}');
      }
      if (response.status == 200) {
        _cache.store('screen', screen.url, response, since: since, withToken: _sentToken);
      }
      screen.url = response.url;
      _display(root, screen, _origin(response), start, isLoad: true);
      await _finish(screen);
    } on Exception catch (error) {
      if (load != screen.latestLoad) return;
      final message = _describe(error);
      if (error is _Outage) {
        if (screen.content != null) {
          screen.update(() => screen.outdatedSince = screen.origin.madeAt);
          screen.isStale = true;
          return;
        }
        if (_displayOutdated(found, screen)) return;
      } else if (screen.origin.isCopy) {
        _cache.delete('screen', screen.url);
        screen.content = null;
      }
      if (screen.content != null) return;
      screen.update(() {
        screen.phase = Phase.failed;
        screen.failure = message;
      });
    } finally {
      _cancel(cover);
    }
  }

  /// What comes after a screen has loaded.
  Future<void> _finish(Screen screen) async {
    // Something changed on the way here.
    if (screen.isStale && identical(screen, visibleScreen)) return load(screen);
    // The screen lists everything, but the user is still searching.
    final search = screen.content?.first((element) => element.tag == 'search');
    if (search != null && (screen.drafts[search.uid] ?? '').isNotEmpty) {
      await perform(search, screen, replacesEarlier: true);
    }
  }

  /// False if the copy can't be read.
  bool _displayCopy(Found found, Screen screen) {
    final root = _parse(found, 'screen');
    if (root == null) return false;
    final Copy(:groups, :madeAt, :etag) = found.copy;
    final origin = ScreenOrigin(groups: groups, madeAt: madeAt, etag: etag, isCopy: true);
    _display(root, screen, origin, _changeCount, isLoad: true);
    return true;
  }

  /// Shows a copy because the server can't be reached. False if there is none for that.
  bool _displayOutdated(Found? found, Screen screen) {
    if (!_canCover(found) || !_displayCopy(found!, screen)) return false;
    screen.update(() => screen.outdatedSince = found.copy.madeAt);
    screen.isStale = true;
    return true;
  }

  ScreenOrigin _origin(Response response) => ScreenOrigin(
    groups: response.quotedList('cache-groups'),
    madeAt: _cache.now(),
    etag: response.headers['etag'],
  );

  /// [start] is the [_changeCount] when the request was sent.
  void _arrived(Screen screen, ScreenOrigin origin, int start) {
    screen.origin = origin;
    screen.outdatedSince = null;
    screen.isStale = _expiry > start || origin.groups.any((group) => (_changedGroups[group] ?? 0) > start);
  }

  /// [isLoad] keeps what the user has typed.
  void _display(Element root, Screen screen, ScreenOrigin origin, int start, {required bool isLoad}) {
    final old = screen.content;
    final Map<String, String> byKey;
    if (old == null) {
      byKey = screen.restoredInput;
      screen.restoredInput = {};
      screen.edited = byKey.keys.toSet();
    } else {
      byKey = {
        if (isLoad)
          for (final field in _fields(old))
            if (!_isSaved(field.element)) field.key: ?screen.drafts[field.element.uid],
      };
    }
    final files = _filesOn(screen)..removeWhere((key, _) => !byKey.containsKey(key));
    screen.update(() {
      screen.drafts = {for (final field in _fields(root)) field.element.uid: ?byKey[field.key]};
      screen.content = root;
      _keepFiles(files, screen);
      screen.isUntouched = true;
      if (isLoad) {
        screen.savedInput = {};
        screen.loadedInput = {for (final field in _fields(root)) field.key: _initialValue(field.element)};
      }
      screen.phase = Phase.loaded;
      _arrived(screen, origin, start);
    });
  }

  void _change(Screen screen, Element content) => screen.update(() {
    screen.content = content;
    screen.isUntouched = false;
  });

  /// An input that saves itself has nothing to keep once the server has answered.
  bool _isSaved(Element input) =>
      _savesItself(input) &&
      !_delays.containsKey(input.uid) &&
      !_changes.containsKey(input.uid);

  bool _savesItself(Element input) => (input.request?.$1 ?? 'GET') != 'GET' && input['include'] != 'form';

  // Saving

  /// Where the user is and what they have entered but not sent, to pass to [start] later. No
  /// content, since the server has a newer copy.
  String? save() {
    // Not restored yet, such as when the server could not be reached.
    if (_baseLayers.isEmpty) return _saved;
    _Json saved(Layer layer, String? tab) => {
      'tab': tab,
      'cover': layer.style == LayerStyle.cover,
      'screens': [
        for (final screen in layer.screens)
          {'url': '${screen.url}', 'title': screen.title, 'input': _unsent(screen)},
      ],
      if (layer.presented case final presented?) 'presented': saved(presented, null),
    };
    return jsonEncode({
      'tab': selectedTab,
      'layers': [
        if (single case final layer?)
          saved(layer, null)
        else
          for (final tab in tabs) saved(tab.layer, tab.id),
      ],
    });
  }

  /// Input the server does not have. Passwords are never saved.
  Map<String, String> _unsent(Screen screen) {
    final content = screen.content;
    if (content == null) return screen.restoredInput;
    return {
      for (final field in _fields(content))
        if (!_savesItself(field.element) &&
            field.element['kind'] != 'password' &&
            !const {'hidden', 'file-field'}.contains(field.element.tag))
          if (value(field.element, screen) case final value when value != screen.loadedInput[field.key])
            field.key: value,
    };
  }

  _Json? _readSaved() {
    try {
      final saved = jsonDecode(_saved ?? 'null');
      return saved is _Json ? saved : null;
    } on FormatException catch (error) {
      _log('Could not restore: $error');
      return null;
    }
  }

  /// Screens load when the user sees them, like any others. The root keeps its URL, since the
  /// shell knows best where a tab starts.
  void _restore(_Json old, Layer layer) {
    final screens = _list(old['screens']);
    layer.root.restoredInput = _strings(screens.firstOrNull?['input']);
    layer.path = [for (final screen in screens.skip(1)) ?_restoreScreen(screen)];
    final sheet = old['presented'];
    if (sheet is! _Json) return;
    final first = _list(sheet['screens']).firstOrNull;
    final root = first == null ? null : _restoreScreen(first);
    if (root == null) return;
    final style = sheet['cover'] == true ? LayerStyle.cover : LayerStyle.sheet;
    layer.presented = Layer(root, style: style, parent: layer);
    _restore(sheet, layer.presented!);
  }

  Screen? _restoreScreen(_Json old) {
    final url = _resolve('${old['url']}', home);
    if (url == null) return null;
    return Screen(url, loadingTitle: '${old['title'] ?? ''}')..restoredInput = _strings(old['input']);
  }

  // What the user does

  /// Runs a control, asking its `confirm` question first.
  Future<void> tap(Element element, Screen screen) async {
    if (element['confirm'] != null) {
      screen.update(() => screen.confirming = element);
    } else {
      await perform(element, screen);
    }
  }

  /// Stores what the user entered, and runs the input's control if it has one.
  void enter(String value, Element element, Screen screen, {Duration delay = Duration.zero}) {
    if (screen.drafts[element.uid] == value) return;
    if (_keyOf(element, screen) case final key?) screen.edited.add(key);
    screen.update(() => screen.drafts[element.uid] = value);
    final trigger = element.trigger;
    if (element.request != null && (trigger == null || trigger is ChangeTrigger)) _schedule(element, screen, delay);
    final form = _formFor('', element, screen);
    if (form?.request != null && form?.trigger is ChangeTrigger) _schedule(form!, screen, delay);
  }

  /// Stores the file that the user chose, unless it is too large. Null takes it away again.
  void pick(PickedFile? file, Element element, Screen screen) {
    final limit = int.tryParse(element['max-size'] ?? '');
    if (file != null && limit != null && file.size > limit) {
      final message = 'That file is too large. Choose one of at most ${sizeText(limit)}.';
      return screen.update(() => screen.errorMessage = message);
    }
    // Another file can have the same name.
    screen.drafts.remove(element.uid);
    screen.files.remove(element.uid);
    if (file != null) screen.files[element.uid] = file;
    enter(file?.name ?? _initialValue(element), element, screen);
  }

  /// Runs an input's or a form's control after a change, unless another one follows within [delay].
  void _schedule(Element element, Screen screen, Duration delay) {
    final key = _keyOf(element, screen);
    _delays.remove(element.uid)?.cancel();
    _delays[element.uid] = Timer(delay, () {
      _delays.remove(element.uid);
      final current = _current(element, key, screen);
      // The new one may have been changed too, and then has a timer of its own.
      if (current == null || _delays.containsKey(current.uid)) return;
      unawaited(perform(current, screen, replacesEarlier: true));
    });
  }

  String? _keyOf(Element element, Screen screen) => element.tag == 'form'
      ? element.id ?? 'form'
      : _inputsOf(screen).where((field) => field.element.uid == element.uid).firstOrNull?.key;

  /// What stands for an element now, if it sends a form that an answer has replaced meanwhile.
  Element? _current(Element element, String? key, Screen screen) {
    final isForm = element.tag == 'form';
    if (!isForm && element['include'] != 'form') return element;
    final same = screen.content?.first((each) => each.uid == element.uid);
    if (same != null) return same;
    if (isForm) return screen.content?.first((each) => each.tag == 'form' && (each.id ?? 'form') == key);
    return _inputsOf(screen).where((field) => field.key == key).firstOrNull?.element;
  }

  /// Sending a form makes the request for its last change pointless.
  void _forgetChange(Element form, Screen screen) {
    _delays.remove(form.uid)?.cancel();
    final change = _changes[form.uid];
    if (change == null) return;
    _changes[form.uid] = change + 1;
    screen.update(() => screen.busy.remove(form.uid));
  }

  /// Stores a suggestion that the user chose. That is no reason to ask for more of them.
  void fillIn(String value, Element element, Screen screen) {
    if (!element.fetchesSuggestions) return enter(value, element, screen);
    _delays.remove(element.uid)?.cancel();
    if (_keyOf(element, screen) case final key?) screen.edited.add(key);
    screen.update(() => screen.drafts[element.uid] = value);
    final form = _formFor('', element, screen);
    if (form?.request != null && form!.trigger is ChangeTrigger) _schedule(form, screen, Duration.zero);
  }

  Future<void> appear(Element element, Screen screen) async {
    if (screen.appeared.add(element.uid)) await perform(element, screen);
  }

  /// One round of `trigger="every 5s"`.
  Future<void> poll(Element element, Screen screen) async {
    if (identical(screen, visibleScreen)) await perform(element, screen);
  }

  // These change at once, since the navigator reads the value back straight away. The future
  // ends when the screen they reveal is up to date.

  Future<void> select(String tab) {
    if (tabs.any((each) => each.id == tab)) _navigate(() => selectedTab = tab);
    return _settle();
  }

  /// For native gestures: swiping back, or the back button.
  Future<void> setPath(List<Screen> path, Layer layer) => _leave([
    for (final screen in layer.path)
      if (!path.contains(screen)) screen,
  ], () => _navigate(() => layer.path = path));

  /// For native gestures: swiping a sheet down.
  Future<void> dismiss({required Layer over}) =>
      _leave(_screensIn(over.presented), () => _navigate(() => over.presented = null));

  // Unsaved changes

  static List<Screen> _screensIn(Layer? layer) => [for (final each in layer?.stack ?? const <Layer>[]) ...each.screens];

  /// Whether closing a sheet that the user sees would lose anything.
  bool isGuarded(Layer layer) =>
      identical(layer.parent?.presented, layer) && guardQuestion(_screensIn(layer)) != null;

  /// The question of a form with changes that would be lost with these screens.
  String? guardQuestion(List<Screen> closing) {
    for (final screen in closing.reversed) {
      bool isChanged(({Element element, String name, String key}) field) =>
          screen.edited.contains(field.key) &&
          !_savesItself(field.element) &&
          value(field.element, screen) != (screen.savedInput[field.key] ?? screen.loadedInput[field.key] ?? _initialValue(field.element));
      final form = screen.content?.first(
        (each) => each.tag == 'form' && (each['guard'] ?? '').isNotEmpty && _fields(each).any(isChanged),
      );
      if (form != null) return form['guard'];
    }
    return null;
  }

  /// Closes screens for the user, who is asked first if that loses anything.
  Future<void> _leave(List<Screen> closing, VoidCallback go) async {
    final question = guardQuestion(closing);
    final screen = visibleScreen;
    if (question == null || screen == null) {
      go();
      return _settle();
    }
    final button = Element.parse(
      utf8.encode('<button/>'),
    ).copyWith(attributes: {'label': 'Discard', 'role': 'destructive', 'confirm': question});
    screen.leaving = (uid: button.uid, go: go);
    screen.update(() => screen.confirming = button);
  }

  /// A form that was sent has nothing left to lose, except what the user changed since.
  void _markSaved(Element form, Map<String, String> sent, Screen screen) {
    for (final (:element, name: _, :key) in _fields(form)) {
      final value = this.value(element, screen);
      if (value != sent[key]) continue;
      screen.edited.remove(key);
      screen.savedInput[key] = value;
    }
  }

  /// Whether the back button does something other than leave the app.
  bool get canGoBack {
    final top = baseLayer?.top;
    if (top == null) return false;
    return top.path.isNotEmpty || top.parent != null || (single == null && selectedTab != tabs.first.id);
  }

  /// The back button: pops a screen, or dismisses the sheet, or returns to the first tab.
  Future<void> back() async {
    final top = baseLayer?.top;
    if (top == null) return;
    if (top.path.isNotEmpty) return setPath(top.path.sublist(0, top.path.length - 1), top);
    if (top.parent case final parent?) return dismiss(over: parent);
    if (tabs.isNotEmpty) return select(tabs.first.id);
  }

  // Running a control

  Future<void> perform(Element element, Screen screen, {bool replacesEarlier = false}) async {
    if (screen.leaving case final leaving? when leaving.uid == element.uid) {
      screen.leaving = null;
      leaving.go();
      return _settle();
    }
    if (element.close case final scope?) {
      // Someone who has just answered its own question is not asked another.
      final closing = element['confirm'] == null ? _closedBy(scope, screen) : const <Screen>[];
      return _leave(closing, () => _close(scope, screen));
    }

    var control = element;
    // What has the values.
    var source = element;
    if (element['submit'] case final id?) {
      final form = _formFor(id, element, screen);
      if (form == null) return _log('No form to submit: $id');
      _forgetChange(form, screen);
      source = form;
      if (element.request == null) control = form;
    } else if (element['include'] == 'form') {
      source = _formFor('', element, screen) ?? element;
    }
    final request = control.request;
    if (request == null) return;
    final (method, address) = request;

    if (control.open == OpenStyle.browser) {
      final url = _absolute(address, screen.url);
      if (url != null && (url.isScheme('http') || url.isScheme('https'))) openExternally?.call(url);
      return;
    }
    var url = _resolve(address, screen.url);
    if (url == null) return _log('Not on this server: $address');

    final values = encodeForm(_submitted(source, screen));
    if (method == 'GET' && values.isNotEmpty) {
      url = Uri.parse('${url.removeFragment()}${url.hasQuery ? '&' : '?'}$values');
    }

    // While a form is filled in, the names of its files are enough.
    final withFiles = method == 'GET' || (replacesEarlier && source.tag == 'form')
        ? const <Element>[]
        : [
            for (final field in _fields(source))
              if (field.element.tag == 'file-field') field.element,
          ];

    if (method == 'GET' && (control.open != null || control['target'] == null)) {
      // A second tap while the first is still animating.
      if (!identical(screen, visibleScreen)) return;
      return _open(url, control.open ?? OpenStyle.push, screen, title: element['loading-title']);
    }

    if (!replacesEarlier && screen.busy.contains(element.uid)) return;
    // Requests can't be called back, so a replaced one is ignored when it arrives.
    final change = _changes[element.uid] = (_changes[element.uid] ?? 0) + 1;
    screen.update(() => screen.busy.add(element.uid));
    final start = _changeCount;
    final sent = {for (final field in _inputsOf(screen)) field.key: value(field.element, screen)};
    try {
      bool isLatest() => change == _changes[element.uid];
      void report(Iterable<Part> parts, double sent) {
        if (!isLatest()) return;
        screen.update(() {
          for (final part in parts) {
            screen.progress[part.uid] = sent;
          }
        });
      }

      final parts = withFiles.isEmpty ? const <Part>[] : _parts(source, screen);
      if (parts.any((part) => part.upload != null)) {
        final answer = await _upload(parts, screen, (part, sent) => report([part], sent));
        if (answer != null) {
          if (isLatest()) await _apply(answer, method, start, control, screen, null);
          return;
        }
        // Closed or changed while the files were on their way.
        if (!isLatest() || _layerOf(screen) == null) return;
      }
      final body = method == 'GET'
          ? null
          : withFiles.isEmpty
          ? RequestBody.form(values)
          : withFiles.every((field) => field['upload'] != null)
          ? RequestBody.form(encodeForm([for (final part in parts) (part.name, part.text ?? '')]))
          : await RequestBody.multipart(parts, (sent) => report(parts.where((part) => part.text == null), sent));
      final response = await _send(method, url, kind: 'fragment', body: body);
      if (method != 'GET' && response.status < 400) {
        _cache.invalidate(response.quotedList('cache-group-invalidation'), url);
      }
      if (response.status < 400) {
        for (final Part(:file) in parts) {
          if (file != null) _references[file] = null;
        }
      }
      if (element['submit'] != null && method != 'GET' && response.status < 400) _markSaved(source, sent, screen);
      if (change == _changes[element.uid]) {
        await _apply(response, method, start, control, screen, replacesEarlier ? sent : null);
      }
    } on Exception catch (error) {
      final message = _describe(error);
      // A failed poll will try again by itself, and suggestions only help.
      final isQuiet = control.trigger is EveryTrigger || control.fetchesSuggestions;
      if (change == _changes[element.uid] && !isQuiet) {
        screen.update(() => screen.errorMessage = message);
      }
    } finally {
      if (change == _changes[element.uid]) {
        _changes.remove(element.uid);
        screen.update(() {
          screen.busy.remove(element.uid);
          for (final field in withFiles) {
            screen.progress.remove(field.uid);
          }
        });
      }
    }
  }

  /// [sent] is what the inputs held, if a change sent the request.
  Future<void> _apply(
    Response response,
    String method,
    int sentAt,
    Element control,
    Screen screen,
    Map<String, String>? sent,
  ) async {
    final succeeded = response.status < 400;
    final updates = <Element>[];
    final content = <Element>[];
    Element? newScreen;
    var isNothing = false;
    final files = succeeded && sent == null ? <String, PickedFile>{} : _filesOn(screen);

    if (response.status == 413 && !_isMarkup(response)) throw _TooLarge();
    if (response.body.isEmpty) {
      if (!succeeded) throw _HttpException('Status ${response.status}');
    } else {
      final root = _document(response);
      switch (root.tag) {
        case 'app':
          if (response.status != 401 || _layerOf(screen) != null) await _replace(root, response);
          return;
        case 'screen':
          newScreen = root;
        case 'response':
          _flatten(root, updates, content);
          isNothing = root.children.isEmpty;
        case 'update':
          updates.add(root);
        default:
          content.add(root);
      }
    }

    final typed = sent == null ? null : _typedSince(sent, screen);

    // 1. The control's own target, then out-of-band updates.
    final style = SwapStyle.values.asNameMap()[control['swap']] ?? SwapStyle.outer;
    final target = parseTarget(control['target'], on: control);
    final empties =
        succeeded &&
        (style == SwapStyle.delete || (style == SwapStyle.inner && method == 'GET' && isNothing));
    if (target != null && (content.isNotEmpty || empties)) {
      final swapped = screen.content?.swap(target, style, content);
      if (swapped == null) {
        _log('No target ${control['target']} on ${screen.url}');
      } else {
        _change(screen, swapped);
      }
    }
    updates.forEach(_applyEverywhere);

    var start = sentAt;
    if (succeeded && method != 'GET') {
      final groups = response.quotedList('cache-group-invalidation');
      // What it brings along already has the change.
      start = ++_changeCount;
      for (final group in groups) {
        _changedGroups[group] = start;
      }
      for (final live in _liveScreens) {
        if (live.origin.groups.any(groups.contains)) live.isStale = true;
      }
    }

    // 2. A whole screen.
    if (newScreen != null) {
      final open = control.open;
      final destination = open == null ? null : _place(open, screen, response.url);
      // Without its ETag, which is that of an answer to something else.
      final origin = ScreenOrigin(groups: response.quotedList('cache-groups'), madeAt: _cache.now());
      _display(newScreen, destination ?? screen, origin, start, isLoad: false);
    }

    if (typed != null) _keep(typed, screen);
    screen.update(() => _keepFiles(files, screen));

    // 3. Navigation: close, tab, open.
    if (CloseScope.values.asNameMap()[response.headers['nav-close']] case final scope?) _close(scope, screen);
    if (response.headers['nav-tab'] case final tab? when tabs.any((each) => each.id == tab)) {
      _navigate(() => selectedTab = tab);
    }
    if (response.headers['nav-open'] case final header?) {
      final space = header.indexOf(' ');
      final open = OpenStyle.values.asNameMap()[space < 0 ? '' : header.substring(0, space)];
      final url = _resolve(header.substring(space + 1), response.url);
      final from = visibleScreen;
      if (open != null && url != null && from != null) await _open(url, open, from);
    }
    await _settle();
  }

  /// A `<response>` may hold others, so servers can compose them.
  void _flatten(Element response, List<Element> updates, List<Element> content) {
    for (final child in response.children) {
      switch (child.tag) {
        case 'response':
          _flatten(child, updates, content);
        case 'update':
          updates.add(child);
        default:
          content.add(child);
      }
    }
  }

  void _applyEverywhere(Element update) {
    for (final screen in _liveScreens) {
      if (screen.content?.apply(update) case final content?) _change(screen, content);
    }
    for (final tab in tabs) {
      if (update['target'] == '#tab-${tab.id}') {
        _navigate(() => tab.element = tab.element.withAttributesOf(update));
      }
    }
  }

  // Navigation

  Future<void> _open(Uri url, OpenStyle style, Screen from, {String? title}) async {
    if (_place(style, from, url, title: title) case final destination?) await load(destination);
  }

  /// Makes room for a screen that opens from another one. Null if that one has closed.
  Screen? _place(OpenStyle style, Screen from, Uri url, {String? title}) {
    final layer = _layerOf(from);
    if (layer == null) return null;
    final destination = Screen(url, loadingTitle: title);
    switch (style) {
      case OpenStyle.push:
        _navigate(() => layer.path = [...layer.path, destination]);
      case OpenStyle.sheet:
        _navigate(() => layer.presented = Layer(destination, style: LayerStyle.sheet, parent: layer));
      case OpenStyle.cover:
        _navigate(() => layer.presented = Layer(destination, style: LayerStyle.cover, parent: layer));
      case OpenStyle.replace:
        from.update(() {
          from.url = url;
          from.content = null;
          from.loadingTitle = title;
        });
        return from;
      case OpenStyle.browser:
        return null;
    }
    return destination;
  }

  /// The screens that [_close] would close.
  List<Screen> _closedBy(CloseScope scope, Screen from) {
    final layer = _layerOf(from);
    if (layer == null) return const [];
    if (scope == CloseScope.root) {
      return _screensIn(_baseLayers.firstWhere((base) => base.stack.contains(layer))).sublist(1);
    }
    final index = layer.path.indexOf(from);
    if (scope == CloseScope.screen && index >= 0) return _screensIn(layer).sublist(index + 1);
    return layer.parent == null ? const [] : _screensIn(layer);
  }

  void _close(CloseScope scope, Screen from) {
    final layer = _layerOf(from);
    if (layer == null) return;
    _navigate(() {
      switch (scope) {
        case CloseScope.screen:
          final index = layer.path.indexOf(from);
          if (index < 0) {
            layer.parent?.presented = null;
          } else {
            layer.path = layer.path.sublist(0, index);
            layer.presented = null;
          }
        case CloseScope.sheet:
          layer.parent?.presented = null;
        case CloseScope.root:
          var base = layer;
          while (base.parent != null) {
            base = base.parent!;
          }
          base.presented = null;
          base.path = const [];
      }
    });
  }

  // Forms

  /// What an input shows: the user's draft, or else the server's value.
  String value(Element element, Screen screen) => screen.drafts[element.uid] ?? _initialValue(element);

  String _initialValue(Element element) => element['value'] ?? inputs[element.tag]?.call(element) ?? '';

  /// Every input, with a key that is the same after the server sends the form again.
  Iterable<({Element element, String name, String key})> _fields(Element root, [String form = '']) sync* {
    final name = root['name'];
    if (inputs.containsKey(root.tag) && name != null) yield (element: root, name: name, key: '$form/$name');
    final inner = root.tag == 'form' ? root.id ?? 'form' : form;
    for (final child in root.children) {
      // Not on screen, since the app knows the input it stands in for.
      if (child.tag == 'fallback' && inputs.containsKey(root.tag)) continue;
      yield* _fields(child, inner);
    }
  }

  Iterable<({Element element, String name, String key})> _inputsOf(Screen screen) =>
      screen.content == null ? const [] : _fields(screen.content!);

  /// Input that an answer must not replace: what is newer than the request, and passwords, which
  /// no answer repeats.
  _Typed _typedSince(Map<String, String> sent, Screen screen) {
    final uids = <int>{};
    final values = <String, ({String value, bool isNewer})>{};
    for (final (:element, name: _, :key) in _inputsOf(screen)) {
      uids.add(element.uid);
      final value = this.value(element, screen);
      final isNewer = value != sent[key];
      if (isNewer || element['kind'] == 'password') values[key] = (value: value, isNewer: isNewer);
    }
    return (uids: uids, values: values);
  }

  void _keep(_Typed typed, Screen screen) => screen.update(() {
    for (final (:element, name: _, :key) in _inputsOf(screen)) {
      final old = typed.values[key];
      if (old == null || typed.uids.contains(element.uid) || element.tag == 'hidden') continue;
      if (old.isNewer || element['value'] == null) screen.drafts[element.uid] = old.value;
    }
  });

  Map<String, PickedFile> _filesOn(Screen screen) => {
    if (screen.files.isNotEmpty)
      for (final field in _inputsOf(screen)) field.key: ?screen.files[field.element.uid],
  };

  /// No answer brings a file back, so it stays chosen when markup replaces its input.
  void _keepFiles(Map<String, PickedFile> files, Screen screen) {
    final old = screen.files;
    if (files.isEmpty && old.isEmpty) return;
    screen.files = {
      for (final (:element, name: _, :key) in _inputsOf(screen))
        if (element.tag == 'file-field') element.uid: ?old[element.uid] ?? files[key],
    };
    screen.files.forEach((uid, file) => screen.drafts[uid] = file.name);
  }

  List<Part> _parts(Element source, Screen screen) => [
    for (final (:element, :name, key: _) in _fields(source))
      if (element.tag != 'file-field')
        for (final value in element.valuesOf(value(element, screen))) Part(name, element.uid, text: value)
      else if (screen.files[element.uid] case final file?)
        Part(name, element.uid, file: file, upload: element['upload']),
  ];

  /// Sends files to where the server wants them, and puts what it calls them in their place.
  /// Returns the server's answer if that is something else, such as an error in the form.
  Future<Response?> _upload(List<Part> parts, Screen screen, void Function(Part, double) onProgress) async {
    for (final part in parts) {
      final Part(:file, upload: address) = part;
      if (file == null || address == null) continue;
      var reference = _references[file];
      if (reference == null) {
        final url = _resolve(address, screen.url);
        if (url == null) throw UploadException('Not on this server: $address');
        final about = encodeForm([('name', file.name), ('type', file.type), ('size', '${file.size}')]);
        final response = await _send('POST', url, kind: 'upload', body: RequestBody.form(about));
        if (response.body.isEmpty) throw UploadException('Status ${response.status}');
        final root = _document(response);
        if (root.tag != 'upload') return response;
        final upload = parseUpload(root, response.url, file.type);
        final int status;
        try {
          status = await uploader(upload, file, (sent) => onProgress(part, sent));
        } on Exception catch (error) {
          throw UploadException(error);
        }
        if (status < 200 || status > 299) throw UploadException('Status $status');
        reference = _references[file] = upload.reference;
      }
      part.text = reference;
    }
    return null;
  }

  List<(String, String)> _submitted(Element control, Screen screen) => [
    for (final field in _fields(control.tag == 'form' ? control : control.copyWith(children: const [])))
      for (final value in field.element.valuesOf(value(field.element, screen))) (field.name, value),
  ];

  /// The form with an id, or the closest one around an element when [id] is empty or "true".
  Element? _formFor(String id, Element element, Screen screen) {
    final isAround = id.isEmpty || id == 'true';
    Element? search(Element root) {
      for (final child in root.children) {
        if (search(child) case final found?) return found;
      }
      if (root.tag != 'form') return null;
      final matches = isAround ? root.first((each) => each.uid == element.uid) != null : root.id == id;
      return matches ? root : null;
    }

    final content = screen.content;
    return content == null ? null : search(content);
  }

  // Requests

  Uri? _absolute(String address, Uri base) {
    try {
      return base.resolve(address);
    } on FormatException {
      return null;
    }
  }

  /// Null for anything outside the app's own origin.
  Uri? _resolve(String? address, Uri base) {
    final url = address == null ? null : _absolute(address, base);
    final isHere = url != null && url.scheme == home.scheme && url.host == home.host && url.port == home.port;
    return isHere ? url : null;
  }

  Future<Response> _send(String method, Uri url, {required String kind, RequestBody? body, String? etag}) async {
    Future<Response> send(String? token) async {
      _sentToken = token != null;
      final request = Request(method, url, {
        if (token != null) 'Authorization': 'Bearer $token',
        'Accept': _mimeType,
        'Hyper-Request': kind,
        'Hyper-Platform': platform,
        'Hyper-Catalogs': _catalogs,
        'If-None-Match': ?etag,
        'Content-Type': ?body?.type,
      }, body?.text, bytes: body?.bytes, onProgress: body?.onProgress);
      try {
        return await transport.send(request);
      } on UnreachableException catch (error) {
        throw _Outage(error);
      }
    }

    final String? token;
    try {
      token = await this.token?.call(false);
    } on Exception catch (error) {
      // Such as a service that can't be reached to renew it.
      throw _Outage(error);
    }
    if (token == null && _cache.hasToken) _cache.clear();
    var response = await send(token);
    if (response.status == 401) {
      final fresh = await _newToken();
      if (fresh != null && fresh != token) response = await send(fresh);
    }
    // A redirect may have led away from the app's own server.
    if (_resolve('${response.url}', home) == null) throw _HttpException('Redirected to ${response.url}');
    return response;
  }

  Future<String?> _newToken() async {
    try {
      return await token?.call(true);
    } on Exception catch (error) {
      // The user has to sign in again, which is what the response is about.
      _log('No new token: $error');
      return null;
    }
  }

  /// Markup is used whatever its status. Other bodies, such as a proxy's error page, are not.
  static bool _isMarkup(Response response) =>
      response.headers['content-type']?.split(';').first.trim() == _mimeType;

  Element _document(Response response) {
    if (!_isMarkup(response)) {
      final error = _HttpException('Status ${response.status}, without markup');
      // A page that isn't from this server, such as a hotel's sign-in page.
      throw response.status < 400 ? _Outage(error) : error;
    }
    return Element.parse(response.body);
  }

  String _describe(Exception error) {
    if (error case _Outage(:final cause?)) return _describe(cause);
    _log('$error');
    if (error is ProtocolException && kDebugMode) return error.message;
    if (error is UnreachableException) return "Can't reach the server. Check your connection and try again.";
    if (error is UploadException) return 'The file could not be uploaded. Please try again.';
    if (error is _TooLarge) return 'That is too large to send.';
    return 'Something went wrong. Please try again.';
  }
}

/// Input to keep, and the inputs from before an answer.
typedef _Typed = ({Set<int> uids, Map<String, ({String value, bool isNewer})> values});

/// The server can't be reached, or can't do its work now.
class _Outage implements Exception {
  _Outage([this.cause]);
  final Exception? cause;
}

class _HttpException implements Exception {
  _HttpException(this.message);
  final String message;

  @override
  String toString() => message;
}

// What was saved is read with care, since another version of the app may have written it.

typedef _Json = Map<String, Object?>;

List<_Json> _list(Object? json) => json is List ? json.whereType<_Json>().toList() : const [];

Map<String, String> _strings(Object? json) => {
  if (json is _Json)
    for (final MapEntry(:key, :value) in json.entries)
      if (value is String) key: value,
};

class _TooLarge implements Exception {}
