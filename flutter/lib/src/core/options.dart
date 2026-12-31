import 'control.dart';
import 'element.dart';

typedef Option = ({String value, String label});

extension Matching on Option {
  bool contains(String text) =>
      [label, value].any((each) => each.toLowerCase().contains(text.trim().toLowerCase()));
}

extension Options on Element {
  List<Option> get options => [
    for (final child in children)
      if (child.tag == 'option') child._asOption,
  ];
  Option get _asOption => (value: this['value'] ?? '', label: this['label'] ?? this['value'] ?? '');

  /// The element of an option, if it has a request.
  Element? controlOf(Option option) => children
      .where((child) => child.tag == 'option' && child.request != null && child._asOption == option)
      .firstOrNull;

  /// Whether a text field asks the server for its options while the user types.
  bool get fetchesSuggestions => tag == 'text-field' && request?.$1 == 'GET' && this['target'] == 'this';

  /// The first few options that fit what was typed. Those from a `get` were chosen by the server.
  List<Option> suggestions(String text) {
    if (text.trim().isEmpty) return const [];
    final options = [
      for (final child in children)
        if (child.tag == 'option' && !child.isDisabled) child._asOption,
    ];
    return (fetchesSuggestions ? options : options.where((option) => option.contains(text))).take(5).toList();
  }
}

extension Choices on Element {
  /// What an input sends under its name: one value, or for a `multi-picker` any number. It holds one on each line.
  List<String> valuesOf(String value) =>
      tag == 'multi-picker' ? value.split('\n').where((line) => line.isNotEmpty).toList() : [value];

  /// Whether the user may choose an option of a picker, or take it back, while the picker holds [value].
  bool allows(String option, String value) {
    final element = children.where((each) => each.tag == 'option' && each['value'] == option).firstOrNull;
    if (element?.isDisabled ?? false) return false;
    final chosen = valuesOf(value);
    final max = int.tryParse(this['max'] ?? '');
    return tag != 'multi-picker' || chosen.contains(option) || max == null || chosen.length < max;
  }

  /// What a picker holds after a tap on an option. Null if that changes nothing.
  String? toggling(String option, String value) {
    if (!allows(option, value)) return null;
    if (tag != 'multi-picker') return option == value ? null : option;
    final chosen = valuesOf(value);
    return [
      for (final each in chosen)
        if (each != option) each,
      if (!chosen.contains(option)) option,
    ].join('\n');
  }

  /// The names and values that a request has for an input. With a `marker`, a `multi-picker` says that it was
  /// there, even if it is empty.
  List<(String, String)> sentAs(String name, String value) => [
    if (this['marker'] case final marker? when tag == 'multi-picker' && marker.isNotEmpty) (marker, 'true'),
    for (final each in valuesOf(value)) (name, each),
  ];

  /// What the user typed, if it may be added to a `multi-picker` as a value of their own.
  String? customValue(String text, List<String> chosen) {
    final typed = text.trim();
    final known = {
      for (final option in options) ...[option.value.toLowerCase(), option.label.toLowerCase()],
      for (final value in chosen) value.toLowerCase(),
    };
    return this['custom'] == 'true' && typed.isNotEmpty && !known.contains(typed.toLowerCase())
        ? typed
        : null;
  }
}
