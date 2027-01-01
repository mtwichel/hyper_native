import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'control.dart';
import 'device.dart';
import 'element.dart';
import 'files.dart';
import 'hyper_event.dart';
import 'links.dart';
import 'location.dart';
import 'message.dart';
import 'navigation.dart';
import 'options.dart';
import 'phone.dart';
import 'reminder.dart';
import 'screen_cache.dart';
import 'server_theme.dart';
import 'shared.dart';
import 'sign_in.dart';
import 'signal.dart';
import 'swap.dart';
import 'transport.dart';
import 'uploads.dart';
import 'words.dart';

const _mimeType = 'application/vnd.hyper+xml';

/// Answers that mean the server can't do its work now.
const _outages = {500, 502, 503, 504};

/// Returns the token to send as `Authorization: Bearer`, or null when nobody is signed in.
///
/// [isRejected] is true after a 401. Then get a new one, even if the old one looks valid.
typedef BearerToken = FutureOr<String?> Function(bool isRejected);

/// Returns the token that the server needs to send this device a notification, or null without the user's
/// permission.
///
/// Only when [mayAsk] is true may it ask the user for that.
typedef PushToken = FutureOr<String?> Function(bool mayAsk);

/// Told what happens in the client, for the app's own analytics or crash reports.
typedef OnEvent = void Function(HyperEvent event);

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
    this.share,
    this.copy,
    this.signIn,
    this.signal,
    this.locate,
    this.reminders,
    Set<String> schemes = const {},
    this.token,
    this.push,
    this.onEvent,
    required this._cache,
    this.patience = const Duration(seconds: 5),
    this.uploader = uploadFile,
    this.shrink,
    this._device = _noDevice,
    this.isPreview = false,
    this.words = const HyperWords(),
    this._isKnown = _knowsNone,
  }) : _catalogs = catalogs.join(', '),
       _schemes = Schemes(schemes);

  /// Whether there is no server. Then nothing is asked, and no screen opens.
  final bool isPreview;

  /// What the next message says. Widgets get theirs from the `HyperScope`, which draws them again.
  HyperWords words;

  /// Sends files to a storage service.
  final Uploader uploader;

  /// Without it, images are sent as they are.
  final Shrink? shrink;

  /// What the server calls the files that were uploaded, until their form is saved.
  final _references = Expando<String>();

  final Uri home;
  final Transport transport;

  /// Maps each input's tag to the value it has when the server gave none.
  final Map<String, String Function(Element)> inputs;
  final String platform;

  /// Returns what to tell the user if it didn't work.
  final Future<Message?> Function(Uri)? openExternally;

  /// False if there is no share sheet here.
  final Future<bool> Function(Shared shared)? share;

  /// False if it didn't work.
  final Future<bool> Function(String text)? copy;

  /// Opens a page for signing in. Without an address, waits for the one that [save] told about.
  final Future<SignInResult> Function(Uri? page)? signIn;

  /// Lets the user feel or hear something.
  final void Function(Signal signal)? signal;

  /// Finds out where the user is.
  final Future<Location> Function({required bool isPrecise})? locate;

  /// Null in an app that can't remind the user.
  final ReminderCenter? reminders;
  SignIn? _signingIn;
  final Schemes _schemes;
  final BearerToken? token;
  final PushToken? push;
  final OnEvent? onEvent;

  /// The last screen that [onEvent] was told about.
  Screen? _shown;
  final String _catalogs;
  final Device Function() _device;
  static Device _noDevice() => const Device();

  /// Whether a tag has a component, so that its `<fallback>` is not shown.
  final bool Function(String tag) _isKnown;
  static bool _knowsNone(String tag) => false;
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

  /// Where this shell takes the token for notifications, and the one it has.
  Uri? _pushUrl;
  String? _pushToken;

  /// What the server has changed about the app's own theme.
  ServerTheme theme = const ServerTheme();

  /// Where this shell has its theme, the last one that arrived, and how many were asked for.
  Uri? _themeUrl;
  SavedTheme? _savedTheme;
  int _themeCount = 0;

  List<AppTab> tabs = const [];

  /// Set instead of [tabs] by an app that has none.
  Layer? single;

  /// What stays beside the tabs. Its elements are drawn as those of a screen, but it is not one: it is in no
  /// layer, and what its controls open, close or say is about the visible screen.
  Screen? accessory;
  String? shellError;
  String selectedTab = '';

  /// The latest thing to tell the user briefly.
  Message? message;

  String? _saved;

  /// An address to open, until the server has answered it with something else than a way to sign in.
  ({Uri url, bool isRefused})? _link;
  final Map<int, Timer> _delays = {};
  final Map<int, int> _changes = {};

  /// The last suggestion with a request that the user chose, by the `uid` of its field.
  final Map<int, Element> _choices = {};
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

  // What the app is told

  void _tell(HyperEventKind kind, Uri url, {String? method, int? status, String? id}) {
    final tell = onEvent;
    if (tell == null || _isDisposed) return;
    final event = HyperEvent(kind, url, method: method, status: status, id: id);
    // On its own, so that a mistake in there stops nothing here.
    scheduleMicrotask(() => tell(event));
  }

  /// Tells about the visible screen once it has something to show, and again after another one did.
  void _tellShown() {
    final screen = visibleScreen;
    if (screen?.content == null || identical(screen, _shown)) return;
    _shown = screen;
    _tell(HyperEventKind.screen, screen!.url, status: screen.origin.status);
  }

  void _tellUsed(Element element, Element control, Screen screen) {
    final (method, address) = control.request ?? (null, null);
    final url = address == null ? null : _absolute(address, screen.url);
    _tell(HyperEventKind.control, url ?? _under(screen).url, method: method, id: element.id);
  }

  /// For an answer that says it is fine but isn't.
  Exception _unusable(Response response, Exception error) {
    if (response.status < 400) _tell(HyperEventKind.failure, response.url, status: response.status);
    return error;
  }

  // What is live

  List<Layer> get _baseLayers => single == null ? [for (final tab in tabs) tab.layer] : [single!];
  Layer? get baseLayer => single ?? tabs.where((tab) => tab.id == selectedTab).firstOrNull?.layer;
  Iterable<Screen> get _liveScreens =>
      _baseLayers.expand((layer) => layer.stack).expand((layer) => layer.screens);
  Screen? get visibleScreen => baseLayer?.top.visibleScreen;

  /// The visible screen for the accessory, or else the screen itself.
  Screen _under(Screen screen) => identical(screen, accessory) ? visibleScreen ?? screen : screen;

  /// Null once the screen has been closed.
  Layer? _layerOf(Screen of) {
    final screen = _under(of);
    return _baseLayers
        .expand((layer) => layer.stack)
        .where((layer) => layer.screens.contains(screen))
        .firstOrNull;
  }

  void _say(Message? message) {
    if (message != null) _navigate(() => this.message = message);
  }

  /// The message has been on screen long enough.
  void finish(Message message) {
    if (this.message == message) this.message = null;
  }

  // Loading

  /// Pass what [save] returned before the system ended the app, to return to the same place.
  Future<void> start({String? restoring}) async {
    _saved = restoring ?? _saved;
    if (_link == null) {
      if (_readSaved()?['link'] case final String link) {
        if (_address(link) case final url?) _link = (url: url, isRefused: false);
      }
    }
    _navigate(() => shellError = null);
    if (_themeCount == 0) {
      final saved = await _cache.theme();
      if (saved != null && _themeCount == 0) _showTheme(saved);
    }
    await _cache.open(_reader);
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
      if (root.tag != 'app') {
        throw _unusable(response, ProtocolException('$home did not answer with an <app>.'));
      }
      if (response.status == 401) {
        _forgetUser();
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
      final isSignedOut = response.status >= 400;
      _build(root, response.url, restoring: isSignedOut ? null : _readSaved(), isSignedOut: isSignedOut);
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

  /// Nothing of theirs stays on the device.
  void _forgetUser() {
    _cache.clear();
    unawaited(reminders?.removeAll());
  }

  Future<void> _replace(Element shell, Response response) async {
    // Someone else may be signed in now.
    _forgetUser();
    _build(shell, response.url, isSignedOut: response.status >= 400);
    _isReplaced = true;
    try {
      await _settle();
    } finally {
      _isReplaced = false;
    }
  }

  void _build(Element shell, Uri base, {_Json? restoring, bool isSignedOut = false}) {
    // Also when the shell is only a way to sign in. That is where it began.
    final waiting = _readSaved();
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
      accessory = _accessoryIn(shell, base);
      final ids = [for (final tab in tabs) tab.id];
      final old = restoring?['tab'];
      selectedTab = ids.contains(old) ? '$old' : ids.firstOrNull ?? '';
      if (_link case (:final url, :final isRefused)) {
        // The server has the last word on who may see an address, so it is asked once, whoever is signed in.
        if (!isSignedOut || !isRefused) _follow(url);
      } else if (restoring == null) {
        if (_resolve(shell['start'], base) case final start?) _follow(start);
      }
    });
    _pushUrl = _resolve(shell['push'], base);
    _pushToken = null;
    refreshPush();
    _findTheme(_resolve(shell['theme'], base));
    final signIn = SignIn.restored(_resolve(waiting?['callback'] as String?, home), waiting?['state']);
    if (signIn != null) unawaited(_signIn(signIn));
  }

  Screen? _accessoryIn(Element shell, Uri base) {
    final element = shell.children.where((child) => child.tag == 'accessory').firstOrNull;
    return element == null ? null : (Screen(base)..content = element);
  }

  List<(String, Uri, Element)> _tabsIn(Element shell, Uri base) {
    final found = <(String, Uri, Element)>[];
    final ids = <String>{};
    for (final element in shell.children) {
      if (element.tag != 'tab') continue;
      if ((element.id, _resolve(element['href'], base)) case (final id?, final url?)) {
        if (ids.add(id)) {
          found.add((id, url, element));
        } else {
          _log('Two tabs have the id $id, so only the first is shown.');
        }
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
    final beside = _accessoryIn(shell, base);
    if (accessory case final old? when beside != null) {
      // One that has changed meanwhile is newer than this answer.
      if (old.isUntouched) old.update(() => old.content = beside.content);
    } else {
      _navigate(() => accessory = beside);
    }
    final push = _resolve(shell['push'], base);
    if (push != _pushUrl) {
      _pushUrl = push;
      _pushToken = null;
      refreshPush();
    }
    final theme = _resolve(shell['theme'], base);
    if (theme != _themeUrl) _findTheme(theme);
    await _settle();
  }

  // The theme

  /// Fetches the theme at [url] behind what shows. Null goes back to the app's own.
  void _findTheme(Uri? url) {
    _themeUrl = url;
    final count = ++_themeCount;
    if (url == null) {
      _savedTheme = null;
      _cache.keepTheme(null);
      if (theme.colors.isNotEmpty) _navigate(() => theme = const ServerTheme());
      return;
    }
    unawaited(_loadTheme(url, count).onError<Exception>((error, _) => _log('No new theme: $error')));
  }

  /// If anything is wrong with the answer, the last theme stays.
  Future<void> _loadTheme(Uri url, int count) async {
    final etag = _savedTheme?.url == url ? _savedTheme?.etag : null;
    final response = await _send('GET', url, kind: 'theme', etag: etag);
    // Another shell may have come in the meantime, for another user.
    if (count != _themeCount || response.status == 304) return;
    if (response.status != 200) throw _HttpException('Status ${response.status}');
    if (_document(response).tag != 'theme') {
      throw _unusable(response, ProtocolException('$url did not answer with a <theme>.'));
    }
    final saved = SavedTheme(url, response.headers['etag'], response.body);
    _showTheme(saved);
    _cache.keepTheme(saved);
  }

  void _showTheme(SavedTheme saved) {
    try {
      final root = Element.parse(saved.markup);
      if (root.tag != 'theme') return;
      _savedTheme = saved;
      _navigate(() => theme = ServerTheme.of(root));
    } on ProtocolException catch (error) {
      _log('$error');
    }
  }

  // Links

  /// Opens a link from outside the app. False if it leads to another server.
  Future<bool> openLink(String text) async {
    final url = _address(text);
    if (url == null) {
      _log('Not a link to this server: $text');
      return false;
    }
    // If there is nothing yet, it opens with the shell.
    if (_baseLayers.isEmpty) {
      _link = (url: url, isRefused: false);
      return true;
    }
    final closing = switch (_placeOf(url)) {
      (:final layer, isRoot: true, tab: _) => _screensIn(layer).sublist(1),
      _ => const <Screen>[],
    };
    await _askToLeave(closing, () {
      _link = (url: url, isRefused: false);
      _navigate(() => _follow(url));
      // Also if it was there already, since something may have happened to it.
      if (_link != null) visibleScreen?.isStale = true;
    });
    return true;
  }

  /// An address on this server, written as the app's own are. Null for any other, however much it looks like one.
  Uri? _address(String text) {
    final url = _absolute(text, home);
    final isHere = url != null && url.hasSameOrigin(home) && !url.authority.contains('@');
    return isHere ? Uri.parse('${home.origin}${url.screen}') : null;
  }

  /// Shows the screen at an address: in the tab that starts there, or on top of the closest one.
  void _follow(Uri url) {
    final place = _placeOf(url);
    if (place == null) {
      _link = null;
      return;
    }
    final (:tab, :layer, :isRoot) = place;
    if (tab != null) selectedTab = tab.id;
    if (isRoot) {
      layer
        ..path = const []
        ..presented = null;
    } else if (layer.top.visibleScreen.url.screen != url.screen) {
      layer.top.path = [...layer.top.path, Screen(url)..isLinked = true];
    }
  }

  /// Where a link opens, and whether that is the first screen there. Null for the app itself.
  ({AppTab? tab, Layer layer, bool isRoot})? _placeOf(Uri url) {
    if (url.screen == home.screen) return null;
    int closeness(AppTab tab) {
      if (tab.url.screen == url.screen) return 1 << 30;
      final folder = tab.url.path.endsWith('/') ? tab.url.path : '${tab.url.path}/';
      return url.path.startsWith(folder) ? folder.length : 0;
    }

    var tab = tabs.where((tab) => tab.id == selectedTab).firstOrNull;
    for (final each in tabs) {
      if (closeness(each) > (tab == null ? 0 : closeness(tab))) tab = each;
    }
    final layer = single ?? tab?.layer;
    if (layer == null) return null;
    return (tab: tab, layer: layer, isRoot: (tab?.url ?? layer.root.url).screen == url.screen);
  }

  /// Moves a screen that was opened by its address to the tab that the server says it belongs to.
  void _move(Screen screen, String? id) {
    final tab = tabs.where((tab) => tab.id == id).firstOrNull;
    final layer = _layerOf(screen);
    if (tab == null || layer == null) return;
    if (!layer.path.contains(screen) || tab.layer.stack.contains(layer)) return;
    final isVisible = identical(screen, visibleScreen);
    _navigate(() {
      layer.path = [
        for (final each in layer.path)
          if (each != screen) each,
      ];
      tab.layer.top.path = [...tab.layer.top.path, screen];
      if (isVisible) selectedTab = tab.id;
    });
  }

  // Copies

  /// Everything the server may have made an answer for. A copy for another is not shown.
  String get _reader => [
    _catalogs,
    ..._device().headers(platform, canPush: push != null, canRemind: reminders != null).values,
  ].join('\n');

  /// What the cache has, unless the user it was for has gone.
  Future<Found?> _copy(String kind, Uri url) async {
    _cache.keepFor(_reader);
    if (!_cache.contains(kind, url)) return null;
    if (_cache.hasToken && await _isTokenGone()) {
      _forgetUser();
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
    _tellShown();
    final screen = visibleScreen;
    if (screen != null && (screen.phase == Phase.idle || screen.isStale)) await load(screen);
  }

  /// Pass how long the app was in the background. After a while, other people and devices have
  /// changed things that no response told this app about.
  Future<void> comeBack({required Duration after}) async {
    // The user may have been in the settings.
    refreshPush();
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
    final isLink = _link?.url.screen == screen.url.screen;

    // A copy is only for a screen with nothing to show. For others, its ETag may save a download.
    final found = await _copy('screen', screen.url);
    if (load != screen.latestLoad) return;
    final use = found?.copy.use(_cache.now());
    if (found != null && screen.content == null && (use == Use.fresh || use == Use.whileRevalidating)) {
      if (_displayCopy(found, screen) && use == Use.fresh) {
        if (isLink) _link = null;
        return _finish(screen);
      }
    }
    final cover = _afterPatience(found, () {
      if (load == screen.latestLoad && screen.content == null) _displayOutdated(found, screen);
    });
    final start = _changeCount;
    final since = _cache.clock;
    try {
      final response = await _send('GET', screen.url, kind: 'screen', etag: found?.copy.etag);
      if (load != screen.latestLoad) return;
      if (isLink && response.status != 401 && !_outages.contains(response.status)) _link = null;
      if (response.status == 304 && found != null) {
        final copy = _cache.confirm(found.copy, response, since: since);
        final origin = ScreenOrigin(groups: copy.groups, madeAt: copy.madeAt, etag: copy.etag, status: 200);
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
      final isRefused = isLink && root.tag == 'app' && response.status == 401;
      if (isRefused) _link = (url: screen.url, isRefused: true);
      if (root.tag == 'app' && (isRefused || !_isReplaced)) {
        // An older screen may still be loading when the user has already signed in again.
        if (_layerOf(screen) != null) await _replace(root, response);
        return;
      }
      if (root.tag != 'screen') {
        throw _unusable(
          response,
          ProtocolException('${screen.url} answered with <${root.tag}>, not a <screen>.'),
        );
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
      await perform(search, screen, replacesEarlier: true, isAutomatic: true);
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
    status: response.status,
  );

  /// Shows markup that came from no server, which is a `<screen>` or what one can hold.
  void preview(String markup) {
    final root = Element.parse(utf8.encode('<screen>$markup</screen>'));
    final screen = Screen(home);
    single = Layer(screen);
    final only = root.children.firstOrNull;
    _display(only?.tag == 'screen' ? only! : root, screen, ScreenOrigin(), _changeCount, isLoad: true);
  }

  /// [start] is the [_changeCount] when the request was sent.
  void _arrived(Screen screen, ScreenOrigin origin, int start) {
    screen.origin = origin;
    screen.outdatedSince = null;
    screen.isStale = _expiry > start || origin.groups.any((group) => (_changedGroups[group] ?? 0) > start);
  }

  /// [isLoad] keeps what the user has typed.
  void _display(Element root, Screen screen, ScreenOrigin origin, int start, {required bool isLoad}) {
    final old = screen.content;
    if (isLoad && screen.isLinked && old == null) _move(screen, root['tab']);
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
      _track(screen);
      _keepFiles(files, screen);
      screen.isUntouched = true;
      if (isLoad) {
        screen.savedInput = {};
        screen.loadedInput = {for (final field in _fields(root)) field.key: _initialValue(field.element)};
      }
      screen.phase = Phase.loaded;
      _arrived(screen, origin, start);
    });
    if (isLoad) _tellShown();
  }

  void _change(Screen screen, Element content) => screen.update(() {
    screen.content = content;
    screen.isUntouched = false;
  });

  /// An input that saves itself has nothing to keep once the server has answered.
  bool _isSaved(Element input) =>
      _savesItself(input) && !_delays.containsKey(input.uid) && !_changes.containsKey(input.uid);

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
          {
            'url': '${screen.url}',
            'title': screen.title,
            'input': _unsent(screen),
            'linked': screen.isLinked,
          },
      ],
      if (layer.presented case final presented?) 'presented': saved(presented, null),
    };
    return jsonEncode({
      'tab': selectedTab,
      if (_signingIn case SignIn(:final callback, :final state)) ...{'callback': '$callback', 'state': state},
      'link': ?_link?.url.toString(),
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
    return Screen(url, loadingTitle: '${old['title'] ?? ''}')
      ..restoredInput = _strings(old['input'])
      ..isLinked = old['linked'] == true;
  }

  // What the user does

  /// Runs a control, asking its question first.
  Future<void> tap(Element element, Screen screen) async {
    if (_isDisabled(element, screen)) return;
    final control = _guarded(element, screen);
    if (control.question != null && !isPreview) {
      final visible = _under(screen);
      visible.update(() => visible.confirming = control);
    } else {
      await perform(element, screen);
    }
  }

  /// Whether an element is off now, which an update may have changed since it was drawn.
  bool _isDisabled(Element element, Screen screen) =>
      (screen.content?.first((each) => each.uid == element.uid) ?? element).isDisabled;

  /// Stores what the user entered, and runs the input's control if it has one.
  void enter(String value, Element element, Screen screen, {Duration delay = Duration.zero}) {
    if (screen.drafts[element.uid] == value || _isDisabled(element, screen)) return;
    if (_keyOf(element, screen) case final key?) screen.edited.add(key);
    screen.update(() => screen.drafts[element.uid] = value);
    final trigger = element.trigger;
    if (element.request != null && (trigger == null || trigger is ChangeTrigger)) {
      _schedule(element, screen, delay);
    }
    final form = _formFor('', element, screen);
    if (form?.request != null && form?.trigger is ChangeTrigger) _schedule(form!, screen, delay);
  }

  /// Stores the file that the user chose, unless it is too large. Null takes it away again.
  /// An image is made smaller first if it has to be.
  void pick(PickedFile? file, Element element, Screen screen) {
    if (_isDisabled(element, screen)) return;
    final key = _keyOf(element, screen);
    unawaited(screen.shrinking.remove(key));
    final pixels = int.tryParse(element['max-pixels'] ?? '') ?? 0;
    if (file == null || key == null || pixels <= 0 || !canShrink(file)) {
      _store(file, element, screen);
      return;
    }
    late final Future<bool> task;
    task = Future(() async {
      final smaller = await shrink?.call(file, pixels) ?? file;
      // The user has chosen again meanwhile.
      if (!identical(screen.shrinking[key], task)) return true;
      unawaited(screen.shrinking.remove(key));
      // An answer may have replaced the input.
      final field = _inputsOf(screen).where((field) => field.key == key).firstOrNull;
      return field == null || _store(smaller, field.element, screen);
    });
    screen.shrinking[key] = task;
  }

  /// False if the file is too large.
  bool _store(PickedFile? file, Element element, Screen screen) {
    final limit = int.tryParse(element['max-size'] ?? '');
    if (file != null && limit != null && file.size > limit) {
      final message = words.fileTooLarge(sizeText(limit, words));
      final visible = _under(screen);
      visible.update(() => visible.errorMessage = message);
      return false;
    }
    // Another file can have the same name.
    screen.drafts.remove(element.uid);
    screen.files.remove(element.uid);
    if (file != null) screen.files[element.uid] = file;
    enter(file?.name ?? _initialValue(element), element, screen);
    return true;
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

  /// Drops a request that something newer has made pointless, such as sending the form that changed.
  void _forgetChange(Element element, Screen screen) {
    _delays.remove(element.uid)?.cancel();
    final change = _changes[element.uid];
    if (change == null) return;
    _changes[element.uid] = change + 1;
    screen.update(() => screen.busy.remove(element.uid));
  }

  /// Stores a suggestion that the user chose, and runs its control if it has one.
  void choose(Option option, Element element, Screen screen) {
    if (_isDisabled(element, screen)) return;
    if (_choices.remove(element.uid) case final older?) _forgetChange(older, screen);
    fillIn(option.value, element, screen);
    final control = element.controlOf(option);
    if (control == null) return;
    _choices[element.uid] = control;
    _schedule(control, screen, Duration.zero);
  }

  /// Stores a suggestion. That is no reason to ask for more of them.
  void fillIn(String value, Element element, Screen screen) {
    if (_isDisabled(element, screen)) return;
    if (!element.fetchesSuggestions) return enter(value, element, screen);
    _delays.remove(element.uid)?.cancel();
    if (_keyOf(element, screen) case final key?) screen.edited.add(key);
    screen.update(() => screen.drafts[element.uid] = value);
    final form = _formFor('', element, screen);
    if (form?.request != null && form!.trigger is ChangeTrigger) _schedule(form, screen, Duration.zero);
  }

  Future<void> appear(Element element, Screen screen) async {
    // It counts once it is no longer disabled.
    if (_isDisabled(element, screen)) return;
    if (screen.appeared.add(element.uid)) await perform(element, screen);
  }

  /// One round of `trigger="every 5s"`.
  Future<void> poll(Element element, Screen screen) async {
    if (identical(_under(screen), visibleScreen)) await perform(element, screen);
  }

  // Controls that wait for their time

  /// The time that [ScreenTimer.at] is in.
  DateTime now() => _cache.now();

  void _track(Screen screen) => screen.timers.track(screen.content, _cache.now(), _isKnown);

  /// How long until something on a screen is due. Null if nothing is, or if the user doesn't see the screen.
  Duration? untilDue(Screen screen) =>
      identical(screen, visibleScreen) ? screen.timers.untilDue(_cache.now()) : null;

  /// Runs what is due on a screen.
  Future<void> runDue(Screen screen) async {
    if (!identical(screen, visibleScreen)) return;
    await Future.wait([
      for (final uid in screen.timers.takeDue(_cache.now()))
        if (screen.content?.first((element) => element.uid == uid) case final element?)
          perform(element, screen, isAutomatic: true),
    ]);
  }

  // These change at once, since the navigator reads the value back straight away. The future
  // ends when the screen they reveal is up to date.

  Future<void> select(String tab) {
    if (tabs.any((each) => each.id == tab)) _navigate(() => selectedTab = tab);
    return _settle();
  }

  /// For native gestures: swiping back, or the back button.
  Future<void> setPath(List<Screen> path, Layer layer) => _askToLeave([
    for (final screen in layer.path)
      if (!path.contains(screen)) screen,
  ], () => _navigate(() => layer.path = path));

  /// For native gestures: swiping a sheet down.
  Future<void> dismiss({required Layer over}) =>
      _askToLeave(_screensIn(over.presented), () => _navigate(() => over.presented = null));

  // Unsaved changes

  static List<Screen> _screensIn(Layer? layer) => [
    for (final each in layer?.stack ?? const <Layer>[]) ...each.screens,
  ];

  /// Whether closing a sheet that the user sees would lose anything.
  bool isGuarded(Layer layer) =>
      identical(layer.parent?.presented, layer) && guardQuestion(_screensIn(layer)) != null;

  /// The question of a form with changes that would be lost with these screens.
  String? guardQuestion(List<Screen> closing) {
    for (final screen in closing.reversed) {
      bool isChanged(({Element element, String name, String key}) field) =>
          screen.edited.contains(field.key) &&
          !_savesItself(field.element) &&
          value(field.element, screen) !=
              (screen.savedInput[field.key] ?? screen.loadedInput[field.key] ?? _initialValue(field.element));
      final form = screen.content?.first(
        (each) => each.tag == 'form' && (each['guard'] ?? '').isNotEmpty && _fields(each).any(isChanged),
      );
      if (form != null) return form['guard'];
    }
    return null;
  }

  /// A control with a `guard` asks what the forms that it may close ask, unless it has a question of its own.
  Element _guarded(Element element, Screen screen) {
    final scope = element.guard;
    if (scope == null || element.question != null) return element;
    final question = guardQuestion([_under(screen), ..._closedBy(scope, screen)]);
    if (question == null) return element;
    return element.copyWith(
      attributes: {
        ...element.attributes,
        'confirm': question,
        'confirm-label': words.discard,
        'role': 'destructive',
      },
    );
  }

  /// Closes screens for the user, who is asked first if that loses anything.
  Future<void> _askToLeave(List<Screen> closing, VoidCallback go) async {
    final question = guardQuestion(closing);
    final screen = visibleScreen;
    if (question == null || screen == null) {
      go();
      return _settle();
    }
    final button = Element.parse(utf8.encode('<button/>'))
        .copyWith(attributes: {'label': words.discard, 'role': 'destructive', 'confirm': question});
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

  /// [isAutomatic] when it was not the user who did it.
  Future<void> perform(Element element, Screen on, {bool replacesEarlier = false, bool? isAutomatic}) async {
    // Its question was on the visible screen.
    final isBeside = accessory?.content?.first((inside) => inside.uid == element.uid) != null;
    final screen = isBeside ? accessory! : on;
    if (screen.leaving case final leaving? when leaving.uid == element.uid) {
      screen.leaving = null;
      leaving.go();
      return _settle();
    }
    if (_isDisabled(element, screen)) return;
    final isByUser = !(isAutomatic ?? (element.trigger is AppearTrigger || element.trigger is EveryTrigger));
    void tellUsed([Element? control]) {
      if (isByUser) _tellUsed(element, control ?? element, screen);
    }

    if (element.close case final scope?) {
      // Someone who has just answered its own question is not asked another.
      final closing = element.question == null ? _closedBy(scope, screen) : const <Screen>[];
      return _askToLeave(closing, () {
        tellUsed();
        _close(scope, screen);
      });
    }
    if (element.isShared || element.copy != null || element.asksForPush) tellUsed();
    if (element.isShared) return _share(element, screen);
    if (element.copy case final text?) return _copyText(text);
    if (element.asksForPush) return _askForPush(element, screen);

    var control = element;
    // What has the values.
    var source = element;
    if (element['submit'] case final id?) {
      final form = _formFor(id, element, screen);
      if (form == null) return _log('No form to submit: $id');
      if (form.isDisabled) return;
      _forgetChange(form, screen);
      source = form;
      if (element.request == null) control = form;
    } else if (element['include'] == 'form') {
      source = _formFor('', element, screen) ?? element;
    }
    final request = control.request;
    if (request == null) return;
    final (method, address) = request;

    if (control.isSignIn || control.open == OpenStyle.browser) tellUsed(control);
    if (control.isSignIn) return _startSignIn(address, control['callback'], screen.url, screen);
    if (control.open == OpenStyle.browser) return _leave(address, screen.url);
    var url = _resolve(address, screen.url);
    if (url == null) return _log('Not on this server: $address');

    // While a form is filled in, the names of its files are enough.
    final withFiles = [
      if (method != 'GET' && !(replacesEarlier && source.tag == 'form'))
        for (final field in _sentFields(source))
          if (field.element.tag == 'file-field') field,
    ];
    for (final field in withFiles) {
      final task = screen.shrinking[field.key];
      if (task == null) continue;
      if (!await task) return;
      return perform(element, screen, replacesEarlier: replacesEarlier, isAutomatic: isAutomatic);
    }

    final values = encodeForm(_submitted(source, screen));
    if (method == 'GET' && values.isNotEmpty) {
      url = Uri.parse('${url.removeFragment()}${url.hasQuery ? '&' : '?'}$values');
    }

    final opensScreen =
        method == 'GET' && (control.open != null || (control['target'] == null && control.tag != 'option'));
    final reminds = element['remind'] != null;
    if ((element.asksForLocation || reminds) && (opensScreen || !element.isRunByHand)) {
      return _log(
        'Only a control that the user runs, and that opens no screen with its request, can have `ask` or `remind`.',
      );
    }
    if (opensScreen) {
      // A second tap while the first is still animating.
      if (!identical(_under(screen), visibleScreen)) return;
      tellUsed(control);
      return _open(url, control.open ?? OpenStyle.push, screen, title: element['loading-title']);
    }

    // One that selects itself is never busy, so that the last of several taps counts.
    final guess = element.selectsItself && !replacesEarlier
        ? screen.guesses.start(screen.content?.first((each) => each.uid == element.uid) ?? element)
        : null;
    if (guess == null && !replacesEarlier && screen.busy.contains(element.uid)) return;
    tellUsed(control);
    // Requests can't be called back, so a replaced one is ignored when it arrives.
    final change = (_changes[element.uid] ?? 0) + 1;
    if (guess == null) _changes[element.uid] = change;
    screen.update(() {
      if (guess == null) screen.busy.add(element.uid);
    });
    bool isLatest({bool isSuccess = true}) =>
        guess == null ? change == _changes[element.uid] : screen.guesses.counts(guess, isSuccess: isSuccess);
    final shell = _shellVersion;
    // The server gets one change after the other, so that it ends with the last too.
    if (guess != null && method != 'GET') await guess.turn;
    final start = _changeCount;
    final sent = {for (final field in _inputsOf(screen)) field.key: value(field.element, screen)};
    try {
      void report(Iterable<Part> parts, double sent) {
        if (!isLatest()) return;
        screen.update(() {
          for (final part in parts) {
            screen.progress[part.uid] = sent;
          }
        });
      }

      final headers = <String, String>{};
      if (element.asksForLocation) {
        final isPrecise = element.asksForPreciseLocation;
        final location = await locate?.call(isPrecise: isPrecise) ?? const NoLocation.unavailable();
        headers['Hyper-Location'] = location.header(isPrecise: isPrecise);
      }
      final reminder = reminds ? Reminder.parse(element, screen.url, _cache.now()) : null;
      if (reminds) {
        final permission = reminder == null ? null : await reminders?.allow();
        headers['Hyper-Reminder'] = (permission ?? ReminderPermission.unavailable).name;
      }
      // Closed while the system was asking.
      if (headers.isNotEmpty && (!isLatest() || _layerOf(screen) == null)) return;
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
          : withFiles.every((field) => field.element['upload'] != null)
          ? RequestBody.form(encodeForm([for (final part in parts) (part.name, part.text ?? '')]))
          : await RequestBody.multipart(
              parts,
              (sent) => report(parts.where((part) => part.text == null), sent),
            );
      final response = await _send(method, url, kind: 'fragment', body: body, headers: headers);
      if (method != 'GET' && response.status < 400) {
        _cache.invalidate(response.quotedList('cache-group-invalidation'), url);
      }
      // Not for someone who has signed out meanwhile.
      if (response.status < 400 && shell == _shellVersion) {
        if (reminder != null && headers['Hyper-Reminder'] == 'granted') await reminders?.set(reminder);
        if (element['forget'] case final id?) await reminders?.remove(id);
      }
      if (response.status < 400) {
        for (final Part(:file) in parts) {
          if (file != null) _references[file] = null;
        }
      }
      if (element['submit'] != null && method != 'GET' && response.status < 400) {
        _markSaved(source, sent, screen);
      }
      if (!isLatest(isSuccess: response.status < 400)) return;
      if (guess != null) {
        if ((response.status < 400, screen.content) case (true, final content?)) {
          _change(screen, screen.guesses.confirm(guess, content));
        }
        screen.update(() => screen.guesses.end(guess));
      }
      await _apply(response, method, start, control, screen, replacesEarlier ? sent : null);
      if ((response.headers['hyper-ask'], visibleScreen) case ('push', final screen?)) {
        await _askForPush(Element.parse(utf8.encode('<button/>')), screen);
      }
    } on Exception catch (error) {
      final message = _describe(error);
      // A failed poll will try again by itself, and suggestions only help.
      final isQuiet = control.trigger is EveryTrigger || control.fetchesSuggestions;
      if (isLatest(isSuccess: false) && !isQuiet) {
        final visible = _under(screen);
        visible.update(() => visible.errorMessage = message);
      }
    } finally {
      if (guess != null) {
        screen.update(() => screen.guesses.end(guess));
      } else if (isLatest()) {
        _changes.remove(element.uid);
        screen.update(() {
          screen.busy.remove(element.uid);
          for (final field in withFiles) {
            screen.progress.remove(field.element.uid);
          }
        });
      }
    }
  }

  // Notifications

  /// Gives the server the token, if it is another one than it has. Never asks the user.
  void refreshPush() {
    if (push == null || _pushUrl == null || _isDisposed) return;
    unawaited(_register(mayAsk: false).then((_) {}, onError: (Object error) => _log('$error')));
  }

  Future<void> _askForPush(Element element, Screen screen) async {
    if (screen.busy.contains(element.uid)) return;
    screen.update(() => screen.busy.add(element.uid));
    final start = _changeCount;
    try {
      final response = await _register(mayAsk: true);
      if (response != null) await _apply(response, 'POST', start, element, screen, null);
    } on Exception catch (error) {
      final message = _describe(error);
      final visible = _under(screen);
      visible.update(() => visible.errorMessage = message);
    } finally {
      screen.update(() => screen.busy.remove(element.uid));
    }
  }

  /// Null if there was nothing to tell the server.
  Future<Response?> _register({required bool mayAsk}) async {
    final (push, url) = (this.push, _pushUrl);
    if (push == null || url == null) {
      _log('Notifications need a push function, and an <app push>.');
      return null;
    }
    final shell = _shellVersion;
    bool isSame() => shell == _shellVersion && url == _pushUrl;
    final token = await push(mayAsk);
    // Someone has signed in or out meanwhile.
    if (!isSame()) {
      refreshPush();
      return null;
    }
    final old = _pushToken;
    if (!mayAsk && token == old) return null;
    _pushToken = token;
    var isDone = false;
    try {
      final known = token ?? old;
      final body = RequestBody.form(
        encodeForm([
          if (known != null) ('token', known),
          ('permission', token == null ? 'denied' : 'granted'),
        ]),
      );
      final response = await _send('POST', url, kind: 'fragment', body: body);
      isDone = response.status < 400;
      if (isDone) _cache.invalidate(response.quotedList('cache-group-invalidation'), url);
      return response;
    } finally {
      // It is sent again next time.
      if (!isDone && isSame()) _pushToken = old;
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
    final message = Message.parse(response.headers['nav-message']);
    var isNothing = false;
    final files = succeeded && sent == null ? <String, PickedFile>{} : _filesOn(screen);
    if (parseSignal(response) case final asked?) signal?.call(asked);

    if (response.status == 413 && !_isMarkup(response)) throw _TooLarge();
    if (response.body.isEmpty) {
      if (!succeeded && !response.navigates) throw _HttpException('Status ${response.status}');
    } else {
      final root = _document(response);
      switch (root.tag) {
        case 'app':
          if (response.status != 401 || _layerOf(screen) != null) {
            _say(message);
            await _replace(root, response);
          }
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
    for (final update in updates) {
      _applyEverywhere(update, typed?.newer ?? const {});
    }
    for (final each in {screen, ..._liveScreens}) {
      _track(each);
    }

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
      final origin = ScreenOrigin(
        groups: response.quotedList('cache-groups'),
        madeAt: _cache.now(),
        status: response.status,
      );
      _display(newScreen, destination ?? _under(screen), origin, start, isLoad: false);
    }

    if (typed != null) _keep(typed, screen);
    screen.update(() => _keepFiles(files, screen));

    // 3. The message, and navigation: close, tab, open.
    _say(message);
    if (CloseScope.values.asNameMap()[response.headers['nav-close']] case final scope?) _close(scope, screen);
    if (response.headers['nav-tab'] case final tab? when tabs.any((each) => each.id == tab)) {
      _navigate(() => selectedTab = tab);
    }
    if (response.headers['nav-open'] case final header?) {
      final space = header.indexOf(' ');
      final open = OpenStyle.values.asNameMap()[space < 0 ? '' : header.substring(0, space)];
      final address = header.substring(space + 1);
      if (header.split(' ') case ['auth', final callback, ...final page] when page.isNotEmpty) {
        _startSignIn(page.join(' '), callback, response.url, screen);
      }
      // It can take a moment to see whether that worked.
      if (open == OpenStyle.browser) unawaited(_leave(address, response.url));
      final url = _resolve(address, response.url);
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

  /// [newer] are the inputs that the user has changed since the request. They keep that.
  void _applyEverywhere(Element update, Set<int> newer) {
    final setsValue = update.children.isEmpty && update['swap'] == null && update['value'] != null;
    final target = setsValue ? parseTarget(update['target'], on: update) : null;
    for (final screen in [..._liveScreens, ?accessory]) {
      final input = target == null ? null : screen.content?.first(target);
      if (input != null && input.tag != 'file-field' && !newer.contains(input.uid)) {
        screen.drafts.remove(input.uid);
      }
      if (screen.content?.apply(update) case final content?) _change(screen, content);
    }
    for (final tab in tabs) {
      if (update['target'] == '#tab-${tab.id}') {
        _navigate(() => tab.element = tab.element.withAttributesOf(update));
      }
    }
  }

  // Signing in

  void _startSignIn(String address, String? callback, Uri base, Screen screen) {
    final page = _schemes.resolve(address, base);
    final signIn = SignIn.of(page, _resolve(callback, base));
    if (signIn != null) {
      unawaited(_signIn(signIn, page: page, screen: screen));
    } else {
      _log('Signing in needs a web address with a state, and a callback on this server: $address');
    }
  }

  /// [page] is null if it is open already, from before this app started.
  Future<void> _signIn(SignIn started, {Uri? page, Screen? screen}) async {
    _signingIn = started;
    final result = await signIn?.call(page) ?? const SignInFailed();
    // Only the latest one counts, and only once.
    if (_isDisposed || !identical(_signingIn, started)) return;
    _signingIn = null;
    if (result is SignInFailed) {
      return _say(Message(words.signInNotOpened, tone: MessageTone.danger));
    }
    final url = started.answer(result);
    if (url == null) {
      // Someone else's link, which could sign this user in to their account.
      return _say(Message(words.signInFailed, tone: MessageTone.danger));
    }
    final from = screen != null && _layerOf(screen) != null ? _under(screen) : visibleScreen;
    if (from == null) return;
    final start = _changeCount;
    try {
      final response = await _send('GET', url, kind: 'fragment');
      if (response.status < 400) _cache.invalidate(response.quotedList('cache-group-invalidation'), url);
      // A GET only because the way back is one. It changes things like a form.
      await _apply(response, 'POST', start, Element.parse(utf8.encode('<sign-in/>')), from, null);
    } on Exception catch (error) {
      // Nobody waits for the answer to that.
      if (result is SignInCancelled) return;
      final message = _describe(error);
      from.update(() => from.errorMessage = message);
    }
  }

  // Navigation

  Future<void> _share(Element element, Screen screen) async {
    final shared = Shared(element, screen.url);
    if (element['share-url'] case final address? when shared.url == null) {
      _log('Not an address to share: $address');
      if (shared.text == null) return;
    }
    if (await share?.call(shared) ?? false) return;
    await _copyText(shared.fullText);
  }

  Future<void> _copyText(String text) async {
    final isCopied = await copy?.call(text) ?? false;
    _say(Message(isCopied ? words.copied : words.notCopied));
  }

  Future<void> _leave(String address, Uri base) async {
    final url = _schemes.resolve(address, base);
    if (url != null) return _say(await openExternally?.call(url));
    if (kDebugMode) _log('Not an allowed scheme: $address');
  }

  Future<void> _open(Uri url, OpenStyle style, Screen from, {String? title}) async {
    if (isPreview) {
      await _send('GET', url, kind: 'screen');
      return;
    }
    if (_place(style, from, url, title: title) case final destination?) await load(destination);
  }

  /// Makes room for a screen that opens from another one. Null if that one has closed.
  Screen? _place(OpenStyle style, Screen opener, Uri url, {String? title}) {
    final from = _under(opener);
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
        if (identical(from, _shown)) _shown = null;
        return from;
      case OpenStyle.browser:
        return null;
    }
    return destination;
  }

  /// The screens that [_close] would close.
  List<Screen> _closedBy(CloseScope scope, Screen closer) {
    final from = _under(closer);
    final layer = _layerOf(from);
    if (layer == null) return const [];
    if (scope == CloseScope.root) {
      return _screensIn(_baseLayers.firstWhere((base) => base.stack.contains(layer))).sublist(1);
    }
    final index = layer.path.indexOf(from);
    if (scope == CloseScope.screen && index >= 0) return _screensIn(layer).sublist(index + 1);
    return layer.parent == null ? const [] : _screensIn(layer);
  }

  void _close(CloseScope scope, Screen closer) {
    final from = _under(closer);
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
          final linked = layer.path.indexWhere((screen) => screen.isLinked);
          if (layer.parent case final parent?) {
            parent.presented = null;
          } else if (linked >= 0 && linked <= layer.path.indexOf(from)) {
            // The address of a sheet opens as a screen, and has to close as one.
            layer.path = layer.path.sublist(0, linked);
          }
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
  String value(Element element, Screen screen) =>
      element.normalized(screen.drafts[element.uid] ?? _initialValue(element));

  String _initialValue(Element element) =>
      element.normalized(element['value'] ?? inputs[element.tag]?.call(element) ?? '');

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

  /// Those with a value to send. As in HTML, a disabled input has none.
  Iterable<({Element element, String name, String key})> _sentFields(Element root) =>
      _fields(root).where((field) => !field.element.isDisabled);

  Iterable<({Element element, String name, String key})> _inputsOf(Screen screen) =>
      screen.content == null ? const [] : _fields(screen.content!);

  /// Input that an answer must not replace: what is newer than the request, and passwords, which
  /// no answer repeats.
  _Typed _typedSince(Map<String, String> sent, Screen screen) {
    final (uids, newer) = (<int>{}, <int>{});
    final values = <String, ({String value, bool isNewer})>{};
    for (final (:element, name: _, :key) in _inputsOf(screen)) {
      uids.add(element.uid);
      final value = this.value(element, screen);
      final isNewer = value != sent[key];
      if (isNewer) newer.add(element.uid);
      if (isNewer || element['kind'] == 'password') values[key] = (value: value, isNewer: isNewer);
    }
    return (uids: uids, newer: newer, values: values);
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
    for (final (:element, :name, key: _) in _sentFields(source))
      if (element.tag != 'file-field')
        for (final (name, value) in element.sentAs(name, value(element, screen)))
          Part(name, element.uid, text: value)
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
          _tell(HyperEventKind.failure, upload.url, method: 'PUT');
          throw UploadException(error);
        }
        if (status < 200 || status > 299) {
          _tell(HyperEventKind.failure, upload.url, method: 'PUT', status: status);
          throw UploadException('Status $status');
        }
        reference = _references[file] = upload.reference;
      }
      part.text = reference;
    }
    return null;
  }

  List<(String, String)> _submitted(Element control, Screen screen) => [
    for (final field in _sentFields(control.tag == 'form' ? control : control.copyWith(children: const [])))
      ...field.element.sentAs(field.name, value(field.element, screen)),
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

  Future<Response> _send(
    String method,
    Uri url, {
    required String kind,
    RequestBody? body,
    String? etag,
    Map<String, String> headers = const {},
  }) async {
    try {
      final response = await _exchange(method, url, kind: kind, body: body, etag: etag, headers: headers);
      final status = response.status;
      if (status >= 400) _tell(HyperEventKind.failure, url, method: method, status: status);
      return response;
    } on Exception {
      _tell(HyperEventKind.failure, url, method: method);
      rethrow;
    }
  }

  Future<Response> _exchange(
    String method,
    Uri url, {
    required String kind,
    required Map<String, String> headers,
    RequestBody? body,
    String? etag,
  }) async {
    Future<Response> send(String? token) async {
      _sentToken = token != null;
      final request = Request(
        method,
        url,
        {
          if (token != null) 'Authorization': 'Bearer $token',
          'Accept': _mimeType,
          'Hyper-Request': kind,
          'Hyper-Platform': platform,
          'Hyper-Catalogs': _catalogs,
          ..._device().headers(platform, canPush: push != null, canRemind: reminders != null),
          if (_pushToken case final token? when method != 'GET' && RegExp(r'^[!-~]+$').hasMatch(token))
            'Hyper-Push-Token': token,
          ...headers,
          'If-None-Match': ?etag,
          'Content-Type': ?body?.type,
        },
        body?.text,
        bytes: body?.bytes,
        onProgress: body?.onProgress,
      );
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
    if (token == null && _cache.hasToken) _forgetUser();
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
      throw _unusable(response, response.status < 400 ? _Outage(error) : error);
    }
    try {
      return Element.parse(response.body);
    } on ProtocolException catch (error) {
      throw _unusable(response, error);
    }
  }

  String _describe(Exception error) {
    if (error case _Outage(:final cause?)) return _describe(cause);
    _log('$error');
    if (error is ProtocolException && kDebugMode) return error.message;
    if (error is UnreachableException) return words.unreachable;
    if (error is UploadException) return words.uploadFailed;
    if (error is _TooLarge) return words.tooLarge;
    return words.somethingWrong;
  }
}

/// Input to keep, and the inputs from before an answer.
typedef _Typed = ({Set<int> uids, Set<int> newer, Map<String, ({String value, bool isNewer})> values});

extension on Uri {
  /// What tells two screens on the same server apart.
  String get screen => '${path.isEmpty ? '/' : path}${hasQuery ? '?$query' : ''}';
}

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
