import 'control.dart';
import 'element.dart';

/// When something on a screen is due.
class ScreenTimer {
  ScreenTimer(this.after, this.at);

  final Duration after;
  final DateTime at;
  bool isDone = false;
}

extension Delay on Element {
  /// How long after it arrived a control with `trigger="after 20s"` is due.
  Duration? get delay => switch (trigger) {
    AfterTrigger(:final delay) => delay,
    _ => null,
  };
}

/// Those of one screen, by the `uid` of their elements.
class ScreenTimers {
  final Map<int, ScreenTimer> _all = {};

  ScreenTimer? operator [](int uid) => _all[uid];

  /// Starts the time of what has just arrived, and forgets what has gone. The rest goes on, unless the
  /// server gave it another time. Tags that are [isKnown] are drawn, so their `<fallback>` is not.
  void track(Element? content, DateTime now, bool Function(String tag) isKnown) {
    final live = <int>{};
    void visit(Element element) {
      if (element.delay case final after?) {
        live.add(element.uid);
        if (_all[element.uid]?.after != after) _all[element.uid] = ScreenTimer(after, now.add(after));
      }
      for (final child in element.children) {
        if (child.tag != 'fallback' || !isKnown(element.tag)) visit(child);
      }
    }

    if (content != null) visit(content);
    _all.removeWhere((uid, _) => !live.contains(uid));
  }

  /// How long until the next one is due. Null if none is left.
  Duration? untilDue(DateTime now) {
    final waiting = [
      for (final timer in _all.values)
        if (!timer.isDone) timer.at.difference(now),
    ]..sort();
    final next = waiting.firstOrNull;
    return next == null || !next.isNegative ? next : Duration.zero;
  }

  /// Those that are due now, each only once.
  List<int> takeDue(DateTime now) {
    final due = [
      for (final MapEntry(:key, value: timer) in _all.entries)
        if (!timer.isDone && !timer.at.isAfter(now)) (key, timer),
    ]..sort((a, b) => a.$2.at.compareTo(b.$2.at));
    for (final (_, timer) in due) {
      timer.isDone = true;
    }
    return [for (final (uid, _) in due) uid];
  }
}
