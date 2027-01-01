import 'dart:async';

import 'package:flutter/widgets.dart' hide Element;

import '../core/hyper_app.dart';
import '../core/navigation.dart';

/// Runs `trigger="after 20s"`. In the background nothing runs, and then it does when the user returns.
class DueControls extends StatefulWidget {
  const DueControls(this.app, this.screen, {super.key, required this.child});
  final HyperApp app;
  final Screen screen;
  final Widget child;

  @override
  State<DueControls> createState() => _DueControlsState();
}

class _DueControlsState extends State<DueControls> {
  late final _lifecycle = AppLifecycleListener(onShow: _schedule);
  Listenable? _changes;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _listen();
  }

  @override
  void didUpdateWidget(DueControls old) {
    super.didUpdateWidget(old);
    if (old.app == widget.app && old.screen == widget.screen) return;
    _changes?.removeListener(_schedule);
    _listen();
  }

  @override
  void dispose() {
    _changes?.removeListener(_schedule);
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _listen() {
    _changes = Listenable.merge([widget.app, widget.screen])..addListener(_schedule);
    _schedule();
  }

  /// Waits for what is due next.
  void _schedule() {
    _timer?.cancel();
    final DueControls(:app, :screen) = widget;
    final wait = app.untilDue(screen);
    if (wait == null) return;
    _timer = Timer(wait, () {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) return;
      unawaited(app.runDue(screen));
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
