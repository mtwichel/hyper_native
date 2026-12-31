import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/device.dart';
import '../core/files.dart';
import '../core/hyper_app.dart';
import '../core/navigation.dart';
import '../core/screen_cache.dart';
import '../core/transport.dart';
import 'external.dart';
import 'hyper_controller.dart';
import 'registry.dart';
import 'screen_view.dart';
import 'server_colors.dart';
import 'sign_in.dart';
import 'signals.dart';
import 'system_reminders.dart';

/// A whole app, driven by the server at [url].
///
/// Use it as the `home` of a `MaterialApp`, and give that a `restorationScopeId` so that the
/// user returns to the same place after the system ends the app.
///
/// Its look is the `theme` and `darkTheme` of that `MaterialApp`, of which the server can replace some colors.
class HyperView extends StatefulWidget {
  const HyperView({
    super.key,
    required this.url,
    required this.registry,
    this.token,
    this.pickFile,
    this.push,
    this.controller,
    this.transport,
    this.schemes = const {},
    this.authScheme,
    this.reminders = false,
  });

  final Uri url;
  final Registry registry;

  /// For signing in with a library such as Firebase or Supabase. Cookies need nothing.
  final BearerToken? token;

  /// Opens a picker for `file-field`, which does nothing without it. Use any package, such as
  /// `image_picker` for photos and `file_selector` for files.
  final PickFile? pickFile;

  /// For notifications. Returns the device's token, and may ask for permission only when `mayAsk` is true.
  final PushToken? push;

  /// Opens links from outside the app.
  final HyperController? controller;
  final Transport? transport;

  /// What `open="browser"` may open besides `http` and `https`, such as `{'mailto', 'webcal'}`.
  final Set<String> schemes;

  /// Where a page that `open="auth"` opened comes back to on iOS, by default the app's bundle ID. On Android
  /// the manifest has it.
  final String? authScheme;

  /// Lets the server have the device remind the user, on Android and iOS. The app needs some settings for it.
  final bool reminders;

  @override
  State<HyperView> createState() => _HyperViewState();
}

class _HyperViewState extends State<HyperView> with RestorationMixin {
  final _device = DeviceReader();
  late final HyperApp _app = HyperApp(
    device: _device.call,
    home: widget.url,
    transport: widget.transport ?? HttpTransport(),
    token: (isRejected) => widget.token?.call(isRejected),
    push: widget.push == null ? null : (mayAsk) => widget.push?.call(mayAsk),
    cache: ScreenCache.shared(widget.url),
    inputs: widget.registry.inputs,
    catalogs: widget.registry.catalogs,
    isKnown: (tag) => widget.registry.lookUp(tag) != null,
    platform: kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
    schemes: widget.schemes,
    openExternally: openOutside,
    share: shareOutside,
    shrink: shrinkImage,
    copy: _copy,
    signIn: _signIn.run,
    locate: locateUser,
    reminders: _reminders,
    signal: (signal) => unawaited(giveSignal(signal, widget.registry.sounds)),
  );
  late final _reminders = widget.reminders && SystemReminders.isSupported ? SystemReminders() : null;
  late final SignInPage _signIn = SignInPage(scheme: widget.authScheme, save: () => _app.save());

  static Future<bool> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } on PlatformException {
      return false;
    }
  }

  final _saved = RestorableStringN(null);
  late final AppLifecycleListener _lifecycle;
  DateTime? _leftAt;

  @override
  String get restorationId => 'hyper ${widget.url}';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: _save,
      onHide: () => _leftAt = DateTime.now(),
      onShow: _comeBack,
    );
  }

  /// Runs once, before the first build, whether or not there is something to restore.
  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_saved, 'app');
    if (!initialRestore) return;
    final saved = _signIn.saved ?? _saved.value;
    widget.controller?.attach(_app, isRestored: saved != null);
    unawaited(_reminders?.listen((link) => unawaited(_app.openLink(link))));
    unawaited(_start(saved));
  }

  Future<void> _start(String? saved) async {
    await _device.load();
    if (mounted) await _app.start(restoring: saved);
  }

  Future<void> _comeBack() async {
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null) return;
    final after = DateTime.now().difference(leftAt);
    await _device.load();
    if (mounted) await _app.comeBack(after: after);
  }

  void _save() {
    _saved.value = _app.save();
    // There may be no next frame to do this in.
    ServicesBinding.instance.restorationManager.flushData();
  }

  @override
  void didUpdateWidget(HyperView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller?.detach(_app);
    widget.controller?.attach(_app, isRestored: false);
  }

  @override
  void dispose() {
    widget.controller?.detach(_app);
    _reminders?.stop();
    _lifecycle.dispose();
    _saved.dispose();
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HyperScope(
    app: _app,
    registry: widget.registry,
    pickFile: widget.pickFile,
    child: ListenableBuilder(
      listenable: _app,
      builder: (context, _) => PopScope(
        canPop: !_app.canGoBack,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_app.back());
        },
        child: Theme(
          data: mergeTheme(Theme.of(context), _app.theme),
          child: Builder(
            builder: (context) => Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: switch (_app) {
                HyperApp(baseLayer: final base?) => _Layers(_app, base),
                HyperApp(shellError: final error?) => LoadFailure(error, retry: _app.start),
                _ => const Loading(),
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// The shell, with the visible tab's sheets on top of it.
class _Layers extends StatelessWidget {
  const _Layers(this.app, this.base);
  final HyperApp app;
  final Layer base;

  @override
  Widget build(BuildContext context) => Navigator(
    pages: [
      _ShellPage(key: const ValueKey('shell'), isOnTop: () => false, child: const _Shell()),
      for (final layer in base.stack.skip(1))
        if (layer.style == LayerStyle.sheet)
          _SheetPage(layer)
        else
          _ShellPage(
            key: ObjectKey(layer),
            isFullscreenDialog: true,
            isOnTop: () => app.baseLayer?.top == layer && layer.path.isEmpty,
            keeps: () => _keeps(app, layer),
            child: _LayerView(layer),
          ),
    ],
    onDidRemovePage: (page) {
      final key = page.key;
      // Only when the user did it. The server's changes, and other tabs' sheets, are gone from
      // the stack by now.
      for (final layer in app.baseLayer?.stack ?? const <Layer>[]) {
        if (layer.parent != null && key == ObjectKey(layer)) {
          unawaited(app.dismiss(over: layer.parent!));
          return;
        }
      }
    },
  );
}

class _Shell extends StatelessWidget {
  const _Shell();

  @override
  Widget build(BuildContext context) {
    final HyperScope(:app, :registry) = HyperScope.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (app.single case final layer?) return _LayerView(layer);
        final selected = app.tabs.indexWhere((tab) => tab.id == app.selectedTab);
        if (selected < 0) return const Loading();
        return Scaffold(
          backgroundColor: Colors.transparent,
          // Every tab keeps its scroll positions.
          body: IndexedStack(
            index: selected,
            children: [for (final tab in app.tabs) _LayerView(tab.layer, key: ObjectKey(tab))],
          ),
          // Material has no bar for one tab.
          bottomNavigationBar: app.tabs.length < 2
              ? null
              : NavigationBar(
                  selectedIndex: selected,
                  onDestinationSelected: (index) {
                    final tab = app.tabs[index];
                    // Tapping the current tab goes back to its start.
                    unawaited(index == selected ? app.setPath(const [], tab.layer) : app.select(tab.id));
                  },
                  destinations: [
                    for (final tab in app.tabs)
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: tab.element['badge'] != null,
                          label: Text(tab.element['badge'] ?? ''),
                          child: Icon(registry.iconNamed(tab.element['icon'] ?? '')),
                        ),
                        label: tab.element['title'] ?? '',
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// One stack of screens.
class _LayerView extends StatelessWidget {
  const _LayerView(this.layer, {super.key});
  final Layer layer;

  @override
  Widget build(BuildContext context) {
    final app = HyperScope.of(context).app;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => Navigator(
        pages: [
          for (final screen in layer.screens)
            _ShellPage(
              key: ObjectKey(screen),
              isOnTop: () => app.visibleScreen == screen,
              keeps: () {
                final index = layer.path.indexOf(screen);
                if (index < 0 || app.guardQuestion([screen]) == null) return false;
                unawaited(app.setPath(layer.path.sublist(0, index), layer));
                return true;
              },
              child: ScreenView(screen, layer),
            ),
        ],
        onDidRemovePage: (page) {
          final index = layer.path.indexWhere((screen) => page.key == ObjectKey(screen));
          if (index >= 0) unawaited(app.setPath(layer.path.sublist(0, index), layer));
        },
      ),
    );
  }
}

/// Whether a sheet stays although the user closed it, because it asks something first.
bool _keeps(HyperApp app, Layer layer) {
  if (!app.isGuarded(layer)) return false;
  unawaited(app.dismiss(over: layer.parent!));
  return true;
}

/// A page whose back gesture works only while it is on top of everything.
///
/// Each tab and sheet has a navigator, and every one of them hears about the gesture.
class _ShellPage extends Page<void> {
  const _ShellPage({
    required super.key,
    required this.isOnTop,
    this.keeps,
    required this.child,
    this.isFullscreenDialog = false,
  });
  final bool Function() isOnTop;

  /// Runs when the user has closed the page. If true, it comes back.
  final bool Function()? keeps;
  final bool isFullscreenDialog;
  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) => _ShellRoute(this);
}

class _ShellRoute extends PageRoute<void> with MaterialRouteTransitionMixin<void> {
  _ShellRoute(_ShellPage page) : super(settings: page, fullscreenDialog: page.isFullscreenDialog);

  _ShellPage get _page => settings as _ShellPage;

  @override
  bool get maintainState => true;

  @override
  bool get popGestureEnabled => super.popGestureEnabled && _page.isOnTop();

  @override
  bool didPop(void result) {
    if (!(_page.keeps?.call() ?? false)) return super.didPop(result);
    // After the gesture, which has its own idea of where the page goes.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller?.forward());
    WidgetsBinding.instance.scheduleFrame();
    return false;
  }

  @override
  Widget buildContent(BuildContext context) => _page.child;
}

class _SheetPage extends Page<void> {
  _SheetPage(this.layer) : super(key: ObjectKey(layer));
  final Layer layer;

  @override
  Route<void> createRoute(BuildContext context) => _SheetRoute(
    this,
    HyperScope.of(context).app,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    barrierLabel: MaterialLocalizations.of(context).scrimLabel,
  );
}

class _SheetRoute extends ModalBottomSheetRoute<void> {
  _SheetRoute(_SheetPage page, this._app, {super.backgroundColor, super.barrierLabel})
    : super(
        settings: page,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        clipBehavior: Clip.antiAlias,
        builder: (_) => FractionallySizedBox(heightFactor: 0.94, child: _LayerView(page.layer)),
      );
  final HyperApp _app;
  Layer get _layer => (settings as _SheetPage).layer;

  @override
  RoutePopDisposition get popDisposition =>
      _app.isGuarded(_layer) ? RoutePopDisposition.doNotPop : super.popDisposition;

  @override
  void onPopInvokedWithResult(bool didPop, void result) {
    super.onPopInvokedWithResult(didPop, result);
    if (!didPop) _keeps(_app, _layer);
  }
}
