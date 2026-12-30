import 'package:material_ui/material_ui.dart' hide Element;

import '../core/options.dart';

/// The options under a text field that fit what the user types.
class Suggestions extends StatelessWidget {
  const Suggestions(this.suggestions, {super.key, required this.onChoose});
  final List<Option> suggestions;
  final ValueChanged<Option> onChoose;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    liveRegion: true,
    label: suggestions.length == 1 ? '1 suggestion' : '${suggestions.length} suggestions',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final option in suggestions) ...[
          const Divider(height: 1),
          InkWell(
            onTap: () => onChoose(option),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: AlignmentDirectional.centerStart,
              child: Text(option.label),
            ),
          ),
        ],
      ],
    ),
  );
}
