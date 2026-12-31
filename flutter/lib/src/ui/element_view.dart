import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import '../core/navigation.dart';
import '../core/slot.dart';
import 'card_view.dart';
import 'nested.dart';
import 'registry.dart';
import 'selected.dart';

List<Widget> buildElements(List<Element> elements, Screen screen) => [
  for (final (key, element) in keyed(elements)) ElementView(element, screen, key: ValueKey(key)),
];

/// An empty state is centered, so it takes the room there is.
bool fillsScreen(Element element) =>
    element.tag == 'empty' ||
    ((element.tag == 'form' || element.tag == 'slot') && element.children.any(fillsScreen));

/// Whether components are rows of a list themselves, rather than inside one.
class RowScope extends InheritedWidget {
  const RowScope({super.key, required this._isRow, required super.child});
  final bool _isRow;

  static bool isRow(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowScope>()?._isRow ?? false;

  @override
  bool updateShouldNotify(RowScope old) => _isRow != old._isRow;
}

/// The side that lines of a `text` align to, which is that of the column around it.
class TextAlignScope extends InheritedWidget {
  const TextAlignScope(this.align, {super.key, required super.child});
  final TextAlign align;

  static TextAlign of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TextAlignScope>()?.align ?? TextAlign.start;

  @override
  bool updateShouldNotify(TextAlignScope old) => align != old.align;
}

/// A column in which an empty state takes the room that is left. The rest has the margins that it has
/// beside a list, which an empty state often stands in for.
class FillingColumn extends StatelessWidget {
  const FillingColumn(this.elements, this.screen, {super.key});
  final List<Element> elements;
  final Screen screen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (key, element) in keyed(elements))
        if (fillsScreen(element))
          Expanded(key: ValueKey(key), child: ElementView(element, screen))
        else
          Padding(
            key: ValueKey(key),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: ElementView(element, screen),
          ),
    ],
  );
}

class ElementView extends StatelessWidget {
  const ElementView(this.element, this.screen, {super.key});
  final Element element;
  final Screen screen;

  @override
  Widget build(BuildContext context) {
    final scope = HyperScope.of(context);
    final component = scope.registry.lookUp(element.tag);
    if (component == null) return _unknown(context);

    final node = Node(element, screen, scope, isRow: RowScope.isRow(context));
    Widget child = Builder(builder: (context) => component.build(context, node));
    if (element.isTappable && !component.handlesTaps) {
      final radius = switch (element.tag) {
        'card' => cardRadius,
        'banner' => bannerRadius,
        _ => null,
      };
      child = TapArea(
        onTap: node.isBusy || node.isDisabled ? null : node.perform,
        isDisabled: node.isDisabled,
        isSelected: node.selection,
        radius: radius,
        child: child,
      );
    } else if (component.handlesTaps && !component.isCore && node.isDisabled) {
      child = TurnedOff(label: node.string('label'), child: child);
    }
    if (isControl(element, handlesTaps: component.handlesTaps)) child = OwnTaps(child: child);
    return withTriggers(element, screen, child);
  }

  Widget _unknown(BuildContext context) {
    final fallback = element.children.where((child) => child.tag == 'fallback').firstOrNull;
    if (fallback != null) {
      final children = buildElements(fallback.children, screen);
      return children.length == 1
          ? children.single
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    if (!kDebugMode) return const SizedBox.shrink();
    return Text(
      'Unknown component <${element.tag}>',
      style: TextStyle(color: Theme.of(context).colorScheme.error, fontFamily: 'monospace'),
    );
  }
}

Widget withTriggers(Element element, Screen screen, Widget child) => switch (element.trigger) {
  AppearTrigger() || EveryTrigger() => _Triggers(element, screen, child: child),
  _ => child,
};

class _Triggers extends StatefulWidget {
  const _Triggers(this.element, this.screen, {required this.child});
  final Element element;
  final Screen screen;
  final Widget child;

  @override
  State<_Triggers> createState() => _TriggersState();
}

class _TriggersState extends State<_Triggers> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_Triggers old) {
    super.didUpdateWidget(old);
    final isTurnedOn = old.element.isDisabled && !widget.element.isDisabled;
    if (old.element.uid != widget.element.uid || isTurnedOn) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    final _Triggers(:element, :screen) = widget;
    switch (element.trigger) {
      case AppearTrigger():
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(HyperScope.of(context).app.appear(element, screen));
        });
      case EveryTrigger(:final interval):
        _timer = Timer(interval, () async {
          // Waits while the app is in the background.
          final state = WidgetsBinding.instance.lifecycleState;
          final isShowing = state != AppLifecycleState.hidden && state != AppLifecycleState.paused;
          if (isShowing) await HyperScope.of(context).app.poll(element, screen);
          // A new element has a timer of its own by now.
          if (mounted && widget.element.uid == element.uid) _schedule();
        });
      default:
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
