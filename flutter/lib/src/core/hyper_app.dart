import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'control.dart';
import 'element.dart';
import 'navigation.dart';
import 'swap.dart';
import 'transport.dart';

const _mimeType = 'application/vnd.hyper+xml';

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
  }) : _catalogs = catalogs.join(', ');

  final Uri home;
  final Transport transport;

  /// Maps each input's tag to the value it has when the server gave none.
  final Map<String, String Function(Element)> inputs;
  final String platform;
  final void Function(Uri)? openExternally;
  final BearerToken? token;
  final String _catalogs;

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
    for (final delay in _delays.values) {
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
    try {
      final response = await _send('GET', home, kind: 'app');
      final root = _document(response);
      if (root.tag != 'app') throw ProtocolException('$home did not answer with an <app>.');
      // With an error, it is not the app that was saved, but a way to sign in.
      _show(root, response.url, restoring: response.status < 400 ? _readSaved() : null);
      await _settle();
    } on Exception catch (error) {
      _navigate(() => shellError = _describe(error));
    }
  }

  /// Whether the first screen of a new shell is loading. That may not answer with yet another shell.
  bool _isReplaced = false;

  Future<void> _replace(Element shell, Response response) async {
    _show(shell, response.url);
    _isReplaced = true;
    try {
      await _settle();
    } finally {
      _isReplaced = false;
    }
  }

  void _show(Element shell, Uri base, {_Json? restoring}) {
    _saved = null;
    Layer layer(Uri url, {String? tab, String? title}) {
      final layer = Layer(Screen(url, loadingTitle: title));
      final old = _list(restoring?['layers']).where((old) => old['tab'] == tab).firstOrNull;
      if (old != null) _restore(old, layer);
      return layer;
    }

    _navigate(() {
      final href = _resolve(shell['href'], base);
      single = href == null ? null : layer(href);
      tabs = [
        for (final element in shell.children)
          if (element.tag == 'tab')
            if ((element.id, _resolve(element['href'], base)) case (final id?, final url?))
              AppTab(id, element, layer(url, tab: id, title: element['title']))
            else
              ..._logged('A <tab> needs an id and an href on this server.'),
      ];
      final ids = [for (final tab in tabs) tab.id];
      final old = restoring?['tab'];
      selectedTab = ids.contains(old) ? '$old' : ids.firstOrNull ?? '';
    });
  }

  List<AppTab> _logged(String message) {
    _log(message);
    return const [];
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
    if (after < const Duration(minutes: 1)) return;
    _expiry = ++_changeCount;
    for (final screen in _liveScreens) {
      screen.isStale = true;
    }
    await _settle();
  }

  /// Fetches a screen, keeping what it shows and what the user has typed meanwhile.
  Future<void> load(Screen screen) async {
    final load = ++screen.latestLoad;
    final start = _changeCount;
    final isRefresh = screen.content != null;
    if (!isRefresh) screen.update(() => screen.phase = Phase.loading);
    try {
      final response = await _send('GET', screen.url, kind: 'screen');
      if (load != screen.latestLoad) return;
      final root = _document(response);
      if (root.tag == 'app' && !_isReplaced) {
        // An older screen may still be loading when the user has already signed in again.
        if (_layerOf(screen) != null) await _replace(root, response);
        return;
      }
      if (root.tag != 'screen') {
        throw ProtocolException('${screen.url} answered with <${root.tag}>, not a <screen>.');
      }
      if (isRefresh && response.status >= 400) throw _HttpException('Status ${response.status}');
      _display(root, screen, response, start, keepingDrafts: isRefresh);
      screen.loadedInput = {for (final field in _fields(root)) field.key: _initialValue(field.element)};
      // Something changed on the way here.
      if (screen.isStale && identical(screen, visibleScreen)) return await this.load(screen);
      // The screen lists everything, but the user is still searching.
      final search = root.first((element) => element.tag == 'search');
      if (search != null && (screen.drafts[search.uid] ?? '').isNotEmpty) {
        await perform(search, screen, replacesEarlier: true);
      }
    } on Exception catch (error) {
      if (load != screen.latestLoad) return;
      final message = _describe(error);
      if (isRefresh) return;
      screen.update(() {
        screen.phase = Phase.failed;
        screen.failure = message;
      });
    }
  }

  /// [start] is the [_changeCount] when the request was sent.
  void _display(Element root, Screen screen, Response response, int start, {required bool keepingDrafts}) {
    final old = screen.content;
    final Map<String, String> byKey;
    if (old == null) {
      byKey = screen.restoredInput;
      screen.restoredInput = {};
    } else {
      byKey = {
        if (keepingDrafts)
          for (final field in _fields(old))
            if (!_isSaved(field.element)) field.key: ?screen.drafts[field.element.uid],
      };
    }
    screen.update(() {
      screen.drafts = {for (final field in _fields(root)) field.element.uid: ?byKey[field.key]};
      screen.content = root;
      screen.groups = response.quotedList('cache-groups');
      screen.isStale = _expiry > start || screen.groups.any((group) => (_changedGroups[group] ?? 0) > start);
      screen.phase = Phase.loaded;
    });
  }

  /// An input that saves itself has nothing to keep once the server has answered.
  bool _isSaved(Element input) =>
      (input.request?.$1 ?? 'GET') != 'GET' &&
      !_delays.containsKey(input.uid) &&
      !_changes.containsKey(input.uid);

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
        if ((field.element.request?.$1 ?? 'GET') == 'GET' && field.element['kind'] != 'password')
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
    screen.update(() => screen.drafts[element.uid] = value);
    final trigger = element.trigger;
    if (element.request == null || (trigger != null && trigger is! ChangeTrigger)) return;
    _delays.remove(element.uid)?.cancel();
    _delays[element.uid] = Timer(delay, () {
      _delays.remove(element.uid);
      unawaited(perform(element, screen, replacesEarlier: true));
    });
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
  Future<void> setPath(List<Screen> path, Layer layer) {
    _navigate(() => layer.path = path);
    return _settle();
  }

  /// For native gestures: swiping a sheet down.
  Future<void> dismiss({required Layer over}) {
    _navigate(() => over.presented = null);
    return _settle();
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
    if (element.close case final scope?) {
      _close(scope, screen);
      return _settle();
    }

    var control = element;
    if (element['submit'] case final id?) {
      final form = _formFor(id, element, screen);
      if (form == null) return _log('No form to submit: $id');
      control = form;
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

    final values = encodeForm(_submitted(control, screen));
    if (method == 'GET' && values.isNotEmpty) {
      url = Uri.parse('${url.removeFragment()}${url.hasQuery ? '&' : '?'}$values');
    }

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
    try {
      final response = await _send(method, url, kind: 'fragment', body: method == 'GET' ? null : values);
      if (change == _changes[element.uid]) await _apply(response, method, start, control, screen);
    } on Exception catch (error) {
      final message = _describe(error);
      // A failed poll will try again by itself.
      if (change == _changes[element.uid] && control.trigger is! EveryTrigger) {
        screen.update(() => screen.errorMessage = message);
      }
    } finally {
      if (change == _changes[element.uid]) {
        _changes.remove(element.uid);
        screen.update(() => screen.busy.remove(element.uid));
      }
    }
  }

  Future<void> _apply(Response response, String method, int sentAt, Element control, Screen screen) async {
    final succeeded = response.status < 400;
    final updates = <Element>[];
    final content = <Element>[];
    Element? newScreen;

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
        case 'update':
          updates.add(root);
        default:
          content.add(root);
      }
    }

    // 1. The control's own target, then out-of-band updates.
    final style = SwapStyle.values.asNameMap()[control['swap']] ?? SwapStyle.outer;
    final target = parseTarget(control['target'], on: control);
    if (target != null && (content.isNotEmpty || (style == SwapStyle.delete && succeeded))) {
      final swapped = screen.content?.swap(target, style, content);
      if (swapped == null) {
        _log('No target ${control['target']} on ${screen.url}');
      } else {
        screen.update(() => screen.content = swapped);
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
        if (live.groups.any(groups.contains)) live.isStale = true;
      }
    }

    // 2. A whole screen.
    if (newScreen != null) {
      final open = control.open;
      final destination = open == null ? null : _place(open, screen, response.url);
      _display(newScreen, destination ?? screen, response, start, keepingDrafts: false);
    }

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
      if (screen.content?.apply(update) case final content?) screen.update(() => screen.content = content);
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

  List<(String, String)> _submitted(Element control, Screen screen) => [
    for (final field in _fields(control.tag == 'form' ? control : control.copyWith(children: const [])))
      (field.name, value(field.element, screen)),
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

  Future<Response> _send(String method, Uri url, {required String kind, String? body}) async {
    Future<Response> send(String? token) => transport.send(
      Request(method, url, {
        if (token != null) 'Authorization': 'Bearer $token',
        'Accept': _mimeType,
        'Hyper-Request': kind,
        'Hyper-Platform': platform,
        'Hyper-Catalogs': _catalogs,
        if (body != null) 'Content-Type': 'application/x-www-form-urlencoded',
      }, body),
    );
    final token = await this.token?.call(false);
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
  Element _document(Response response) {
    if (response.headers['content-type']?.split(';').first.trim() != _mimeType) {
      throw _HttpException('Status ${response.status}, without markup');
    }
    return Element.parse(response.body);
  }

  String _describe(Exception error) {
    _log('$error');
    if (error is ProtocolException && kDebugMode) return error.message;
    if (error is UnreachableException) return "Can't reach the server. Check your connection and try again.";
    return 'Something went wrong. Please try again.';
  }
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
