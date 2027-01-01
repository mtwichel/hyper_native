import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/hyper_app.dart';
import '../core/list_part.dart';
import '../core/message.dart';
import '../core/navigation.dart';
import '../core/slot.dart';
import 'bars.dart';
import 'buttons.dart';
import 'due_controls.dart';
import 'element_view.dart';
import 'message_view.dart';
import 'list_view.dart';
import 'main_actions.dart';
import 'nested.dart';
import 'registry.dart';
import 'screen_bar.dart';

class ScreenView extends StatefulWidget {
  const ScreenView(this.screen, this.layer, {super.key});
  final Screen screen;
  final Layer layer;

  @override
  State<ScreenView> createState() => _ScreenViewState();
}

class _ScreenViewState extends State<ScreenView> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  Screen get _screen => widget.screen;
  HyperApp? _app;
  Message? _shown;
  bool _isOverPicture = true;

  @override
  void initState() {
    super.initState();
    _screen.addListener(_ask);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = HyperScope.of(context).app;
    if (app == _app) return;
    _app?.removeListener(_tell);
    _app = app..addListener(_tell);
    _tell();
  }

  /// Shows the app's brief message while this is the visible screen. The next one then takes over.
  void _tell() {
    if (_app?.message == null || _app?.message == _shown) return;
    // After the frame, since one response can show a message and also go somewhere else.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _showMessage())
      ..ensureVisualUpdate();
  }

  void _showMessage() {
    final (app, messenger) = (_app, _messenger.currentState);
    final message = app?.message;
    if (!mounted || messenger == null || message == null || message == _shown) return;
    if (app?.visibleScreen != _screen) return;
    _shown = message;
    messenger.clearSnackBars();
    unawaited(messenger.showSnackBar(messageBar(context, message)).closed.then((_) => app?.finish(message)));
  }

  @override
  void dispose() {
    _app?.removeListener(_tell);
    _screen.removeListener(_ask);
    super.dispose();
  }

  /// Shows what needs an overlay: a question or an error.
  void _ask() {
    if (_screen.confirming case final element?) {
      _screen.confirming = null;
      unawaited(_confirm(element));
    }
    if (_screen.errorMessage case final message?) {
      _screen.errorMessage = null;
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _confirm(Element element) async {
    final HyperScope(:app, :words) = HyperScope.of(context);
    final question = element.question!;
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: Text(question.title),
        content: question.message == null ? null : Text(question.message!),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(words.cancel)),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: element['role'] == 'destructive'
                ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error)
                : null,
            child: Text(question.button ?? words.ok),
          ),
        ],
      ),
    );
    if (isConfirmed ?? false) await app.perform(element, _screen);
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    key: _messenger,
    child: DueControls(
      HyperScope.of(context).app,
      _screen,
      child: ListenableBuilder(listenable: _screen, builder: (context, _) => _build(context)),
    ),
  );

  Widget _build(BuildContext context) {
    final scope = HyperScope.of(context);
    final content = _screen.content;
    final items = [
      for (final toolbar in content?.children ?? const <Element>[])
        if (toolbar.tag == 'toolbar') ...drawn(toolbar.children),
    ];
    List<Element> placed(Set<String> placements) => [
      for (final item in items)
        if (placements.contains(item['placement'] ?? 'primary')) item,
    ];
    Node node(Element element) => Node(element, _screen, scope);

    final hasPicture = reachesTop(content);
    final isOver = hasPicture && _isOverPicture;
    final custom = placed({'title'});
    // The buttons can be read on a picture, but not the title.
    final title = custom.isEmpty
        ? Text(isOver ? '' : _screen.title)
        : OnBar(child: ElementView(custom.first, _screen));

    final leading = placed({'cancel', 'leading'});
    final isApple = Theme.of(context).platform == TargetPlatform.iOS;
    final Widget? navigation;
    if (leading.isNotEmpty) {
      navigation = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in leading)
            ToolbarButton(node(item), closes: !isApple && item['placement'] == 'cancel'),
        ],
      );
    } else if (widget.layer.path.contains(_screen)) {
      navigation = BackButton(onPressed: scope.app.back);
    } else {
      navigation = null;
    }
    // An iOS "Cancel" is a word, and needs more room than an icon.
    final hasWord = isApple && leading.any((item) => item['icon'] == null);
    final leadingWidth = hasWord ? 96.0 : 56.0 * (leading.isEmpty ? 1 : leading.length);

    final secondary = placed({'secondary'});
    final actions = [
      for (final item in placed({'primary', 'confirm'})) ToolbarButton(node(item)),
      if (secondary.isNotEmpty)
        OverflowMenu(scope.words.more, Icons.adaptive.more, [for (final item in secondary) node(item)]),
    ];

    final search = content?.children.where((child) => child.tag == 'search').firstOrNull;
    final searchBar = search == null
        ? null
        : PreferredSize(preferredSize: const Size.fromHeight(64), child: _SearchField(node(search)));

    final bars = BarColors.of(context);

    // One main action floats, as Android's own apps have it. Anything more needs a bar.
    final bottom = placed({'bottom'});
    final floating = bottom.length == 1 && bottom.single['style'] == 'primary' ? node(bottom.single) : null;
    final floats = [
      for (final item in placed({'floating'})) node(item),
    ];
    final pinned = [
      for (final item in placed({'pinned'})) node(item),
    ];
    final bar = bottom.isEmpty || floating != null
        ? null
        : BottomAppBar(
            color: Theme.of(context).bottomAppBarTheme.color ?? bars?.bar,
            child: Row(children: [for (final item in bottom) ToolbarButton(node(item))]),
          );

    final loaded = switch (_screen) {
      Screen(content: final content?) => RefreshIndicator.adaptive(
        onRefresh: () => scope.app.load(_screen),
        edgeOffset: hasPicture ? MediaQuery.paddingOf(context).top : 0,
        child: _Body(
          content,
          _screen,
          floatingButtons: floats.length + (floating == null ? 0 : 1),
          reachesTop: hasPicture,
        ),
      ),
      Screen(phase: Phase.failed, :final failure) => LoadFailure(
        failure ?? '',
        retry: () => scope.app.load(_screen),
      ),
      // In a tab nobody has opened, a spinner would turn unseen.
      Screen(phase: Phase.idle) => const SizedBox.shrink(),
      _ => const Loading(),
    };
    // Always a column, so that the notice comes and goes without starting the content anew.
    final column = Column(
      children: [
        if (_screen.outdatedSince case final since?)
          SafeArea(top: hasPicture, bottom: false, left: false, right: false, child: _OutdatedNotice(since)),
        Expanded(key: const ValueKey('content'), child: loaded),
      ],
    );
    final background = Theme.of(context).colorScheme.surfaceContainerLow;
    // A large title would push a picture down.
    final isLarge = content?['title-display'] == 'large' && !hasPicture && !hidesBar(content);
    final body = PictureEdge(
      ratio: hasPicture ? _pictureRatio(content!) : null,
      isOver: _isOverPicture,
      hasBar: !hidesBar(content),
      onChanged: (isOver) => setState(() => _isOverPicture = isOver),
      child: column,
    );

    return Scaffold(
      backgroundColor: background,
      extendBodyBehindAppBar: hasPicture,
      appBar: isLarge || hidesBar(content)
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: isOver ? Colors.transparent : bars?.bar ?? background,
              foregroundColor: bars?.onBar,
              systemOverlayStyle: hasPicture ? overlayStyle(context) : null,
              leading: navigation == null ? null : OnPicture(isOver: isOver, child: navigation),
              leadingWidth: leadingWidth,
              title: title,
              actions: [for (final action in actions) OnPicture(isOver: isOver, child: action)],
              actionsPadding: const EdgeInsets.only(right: 4),
              centerTitle: isApple,
              bottom: searchBar,
            ),
      body: isLarge
          ? NestedScrollView(
              headerSliverBuilder: (context, isScrolled) => [
                SliverAppBar.large(
                  automaticallyImplyLeading: false,
                  backgroundColor: bars?.bar ?? background,
                  foregroundColor: bars?.onBar,
                  forceElevated: isScrolled,
                  leading: navigation,
                  leadingWidth: leadingWidth,
                  title: title,
                  actions: actions,
                  actionsPadding: const EdgeInsets.only(right: 4),
                  bottom: searchBar,
                ),
              ],
              // The large bar is below the status bar already.
              body: MediaQuery.removePadding(context: context, removeTop: true, child: body),
            )
          : body,
      floatingActionButton: floats.isNotEmpty
          ? FloatingActions([...floats, ?floating])
          : floating == null
          ? null
          : Dimmed(
              // It has no disabled look of its own.
              isDisabled: floating.isDisabled,
              child: FloatingActionButton.extended(
                // Screens move on their own. The button would otherwise fly between them.
                heroTag: null,
                onPressed: floating.isEnabled ? floating.perform : null,
                icon: floating.element['icon'] == null ? null : Icon(floating.icon('icon')),
                label: Text(floating.string('label') ?? ''),
              ),
            ),
      bottomNavigationBar: pinned.isEmpty ? bar : PinnedActions(pinned, bar: bar),
    );
  }
}

double _pictureRatio(Element content) {
  final image = (listParts(content.children).first as ContentPart).element;
  final ratio = image['shape'] == 'circle' ? null : double.tryParse(image['ratio'] ?? '');
  return ratio != null && ratio > 0 ? ratio : 1;
}

/// Says that a screen is old, because the server can't be reached.
class _OutdatedNotice extends StatelessWidget {
  const _OutdatedNotice(this.since);
  final DateTime since;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dates = MaterialLocalizations.of(context);
    final is24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final time = dates.formatTimeOfDay(TimeOfDay.fromDateTime(since), alwaysUse24HourFormat: is24);
    final isToday = DateUtils.isSameDay(since, DateTime.now());
    final when = isToday ? time : '${dates.formatShortMonthDay(since)}, $time';
    return Container(
      width: double.infinity,
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        HyperScope.of(context).words.showingOld(when),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.content, this.screen, {required this.floatingButtons, required this.reachesTop});
  final Element content;
  final Screen screen;
  final int floatingButtons;
  final bool reachesTop;

  @override
  Widget build(BuildContext context) => BottomSpace(
    16 + 72.0 * floatingButtons,
    child: ScreenList(content.children, screen, reachesTop: reachesTop),
  );
}

/// Room at the end of a list, so that a floating button never covers the last row.
class BottomSpace extends InheritedWidget {
  const BottomSpace(this.height, {super.key, required super.child});
  final double height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BottomSpace>()?.height ?? 16;

  @override
  bool updateShouldNotify(BottomSpace old) => height != old.height;
}

class _SearchField extends StatefulWidget {
  const _SearchField(this.node);
  final Node node;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final _controller = TextEditingController(text: widget.node.value);

  @override
  void didUpdateWidget(_SearchField old) {
    super.didUpdateWidget(old);
    if (_controller.text != widget.node.value) _controller.text = widget.node.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: SearchBar(
        controller: _controller,
        enabled: !widget.node.isDisabled,
        hintText: widget.node.string('placeholder'),
        elevation: const WidgetStatePropertyAll(0),
        leading: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search)),
        textInputAction: TextInputAction.search,
        onChanged: (text) => widget.node.enter(text, delay: Node.typingDelay),
        trailing: [
          if (widget.node.value.isNotEmpty)
            IconButton(
              onPressed: widget.node.isDisabled ? null : () => widget.node.value = '',
              tooltip: widget.node.words.clearSearch,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    ),
  );
}

class Loading extends StatelessWidget {
  const Loading({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator.adaptive());
}

class LoadFailure extends StatelessWidget {
  const LoadFailure(this.message, {super.key, required this.retry});
  final String message;
  final Future<void> Function() retry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = HyperScope.of(context).words;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(words.loadFailed, style: theme.textTheme.titleLarge),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            FilledButton(onPressed: retry, child: Text(words.retry)),
          ],
        ),
      ),
    );
  }
}
