import 'element.dart';

enum OpenStyle { push, sheet, cover, replace, browser }

enum CloseScope { screen, sheet, root }

sealed class Trigger {
  const Trigger();

  static final _timed = RegExp(r'^(every|after) (\d+(?:\.\d+)?)s$');

  static Trigger? parse(String? text) {
    switch (text) {
      case null:
        return null;
      case 'tap':
        return const TapTrigger();
      case 'change':
        return const ChangeTrigger();
      case 'appear':
        return const AppearTrigger();
    }
    final match = _timed.firstMatch(text);
    final seconds = double.tryParse(match?[2] ?? '');
    if (seconds == null || seconds < 0.5) return null;
    final time = Duration(milliseconds: (seconds * 1000).round());
    return match![1] == 'every' ? EveryTrigger(time) : AfterTrigger(time);
  }
}

class TapTrigger extends Trigger {
  const TapTrigger();
}

class ChangeTrigger extends Trigger {
  const ChangeTrigger();
}

class AppearTrigger extends Trigger {
  const AppearTrigger();
}

class EveryTrigger extends Trigger {
  const EveryTrigger(this.interval);
  final Duration interval;
}

/// Once, that long after the element arrived.
class AfterTrigger extends Trigger {
  const AfterTrigger(this.delay);
  final Duration delay;
}

extension Control on Element {
  /// The method and the address.
  (String, String)? get request {
    for (final method in const ['get', 'post', 'put', 'patch', 'delete']) {
      if (this[method] case final address?) return (method.toUpperCase(), address);
    }
    return null;
  }

  OpenStyle? get open => OpenStyle.values.asNameMap()[this['open']];
  CloseScope? get close => CloseScope.values.asNameMap()[this['close']];

  /// What the answer to its request may close, which has to be asked about first.
  CloseScope? get guard => tag != 'form' && request != null && close == null && this['submit'] == null
      ? CloseScope.values.asNameMap()[this['guard']]
      : null;

  /// Whether it has something for the system's share sheet, with no request.
  bool get isShared => this['share'] != null || this['share-url'] != null;

  /// Text for the clipboard, with no request.
  String? get copy => this['copy'];
  bool get asksForPush => this['ask'] == 'push';
  Trigger? get trigger => Trigger.parse(this['trigger']);

  /// Whether the server has turned it off. That goes for nothing inside it.
  bool get isDisabled => this['disabled'] == 'true';

  /// Whether the server says that it is chosen.
  bool get isSelected => this['selected'] == 'true';

  /// Whether it shows that it is selected before the server has answered.
  bool get selectsItself => this['select'] == 'true' && request != null;

  /// Whether a tap on this element does something.
  bool get isTappable =>
      (trigger == null || trigger is TapTrigger) &&
      tag != 'form' &&
      tag != 'countdown' &&
      (request != null || close != null || isShared || copy != null || asksForPush || this['submit'] != null);
}
