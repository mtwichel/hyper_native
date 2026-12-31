import 'package:material_ui/material_ui.dart' hide Element;

import 'registry.dart';

/// What is wrong with an input, in the style of a text field's error.
class ErrorText extends StatelessWidget {
  const ErrorText(this.error, {super.key});
  final String error;

  /// Null when nothing is wrong. As a tile's subtitle, it is read aloud with the rest of the tile.
  static Widget? of(Node node) => switch (node.string('error')) {
    final error? => ErrorText(error),
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(error, style: textTheme.bodySmall?.copyWith(color: colorScheme.error)),
    );
  }
}

/// What an input shows for its value.
Color valueColor(BuildContext context, Node node) =>
    node.isDisabled ? Theme.of(context).disabledColor : Theme.of(context).colorScheme.primary;
