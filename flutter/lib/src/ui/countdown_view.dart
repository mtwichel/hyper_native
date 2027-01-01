import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/timers.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'registry.dart';

/// The time that is left, as text or as a bar. Its request is sent by its screen.
class CountdownView extends StatefulWidget {
  const CountdownView(this.node, {super.key});
  final Node node;

  @override
  State<CountdownView> createState() => _CountdownViewState();
}

class _CountdownViewState extends State<CountdownView> {
  late final _lifecycle = AppLifecycleListener(onShow: _tick);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _tick() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final whole = node.element.delay ?? Duration.zero;
    final end = node.end;
    final time = end == null ? whole : end.difference(node.now());
    final left = TimeLeft(time);
    _timer?.cancel();
    if (end != null && left.seconds > 0) {
      // When the next second begins.
      final wait = time - Duration(seconds: left.seconds - 1);
      _timer = Timer(wait < _least ? _least : wait, _tick);
    }

    final color = toneOf(context, node);
    final Widget child;
    if (node.string('style') == 'bar') {
      final total = node.number('total') ?? whole.inMilliseconds / 1000;
      child = LinearProgressIndicator(
        value: total > 0 ? (left.seconds / total).clamp(0, 1) : 0,
        color: color,
      );
    } else {
      child = Text(
        left.clock,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: color ?? Theme.of(context).colorScheme.onSurface,
          // Digits of one width, so that nothing moves.
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }
    return Padding(
      padding: RowScope.isRow(context) ? rowPadding : EdgeInsets.zero,
      // Read when the user goes there, and not whenever it changes, since it is no live region.
      child: Semantics(
        label: '${node.string('label') ?? node.words.timeLeft}: ${left.spoken(node.words)}',
        excludeSemantics: true,
        child: child,
      ),
    );
  }

  static const _least = Duration(milliseconds: 50);
}
