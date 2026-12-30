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
      if (child.tag == 'option') (value: child['value'] ?? '', label: child['label'] ?? child['value'] ?? ''),
  ];

  /// Whether a text field asks the server for its options while the user types.
  bool get fetchesSuggestions => tag == 'text-field' && request?.$1 == 'GET' && this['target'] == 'this';

  /// The first few options that fit what was typed. Those from a `get` were chosen by the server.
  List<Option> suggestions(String text) {
    if (text.trim().isEmpty) return const [];
    return (fetchesSuggestions ? options : options.where((option) => option.contains(text))).take(5).toList();
  }
}
