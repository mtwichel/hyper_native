import 'dart:async';

import 'control.dart';
import 'element.dart';

/// What a control with `select` expects the server to answer.
class Guess {
  Guess(this._group, this._key, {required bool isOn, Future<void>? turn})
    : _isOn = isOn,
      turn = turn ?? Future.value();
  final String? _group;

  /// What the selected element still has after the server has replaced it: its id, or the address it asks.
  final String? _key;
  final bool _isOn;

  /// When the earlier ones have been answered.
  final Future<void> turn;
  final _finished = Completer<void>();

  bool _isAbout(Element element) => _group != null
      ? element['group'] == _group
      : element['group'] == null && element.selectsItself && element._guessKey == _key;
  bool _isSelected(Element element) => element._guessKey == _key && _isOn;
  bool _isRival(Guess other) => _isLike(other._group, other._key);
  bool _isLike(String? group, String? key) => _group == group && (group != null || _key == key);
}

extension on Element {
  String? get _guessKey => id ?? request?.$2;

  Element _selecting(Guess guess) => copyWith(
    attributes: guess._isAbout(this) ? {...attributes, 'selected': '${guess._isSelected(this)}'} : null,
    children: [for (final child in children) child._selecting(guess)],
  );
}

/// Lies on top of what the server sent, so taking a guess back shows what was there.
class Guesses {
  /// Those with a request running, the latest one last.
  final List<Guess> _waiting = [];

  /// Those that a later one of the same group has outdated.
  final Set<Guess> _outdated = {};

  bool isSelected(Element element) =>
      _waiting.reversed.where((each) => each._isAbout(element)).firstOrNull?._isSelected(element) ??
      element.isSelected;

  Guess start(Element element) {
    final (group, key) = (element['group'], element._guessKey);
    final earlier = _waiting.where((each) => each._isLike(group, key)).lastOrNull;
    final guess = Guess(
      group,
      key,
      isOn: group != null || !isSelected(element),
      turn: earlier?._finished.future,
    );
    _waiting.add(guess);
    return guess;
  }

  /// Whether its answer still counts: not after that of a later one, and a failure not while a later one waits.
  bool counts(Guess guess, {required bool isSuccess}) =>
      !_outdated.contains(guess) &&
      (isSuccess || !_waiting.skip(_waiting.indexOf(guess) + 1).any(guess._isRival));

  void end(Guess guess) {
    if (!guess._finished.isCompleted) guess._finished.complete();
    _waiting.remove(guess);
    _outdated.remove(guess);
  }

  /// The server agrees. What it sends along comes on top of that.
  Element confirm(Guess guess, Element content) {
    _outdated.addAll(_waiting.takeWhile((each) => each != guess).where(guess._isRival));
    _waiting.removeWhere((each) => each == guess || _outdated.contains(each));
    return content._selecting(guess);
  }
}
