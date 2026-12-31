import 'package:material_ui/material_ui.dart' hide Element;

import '../core/options.dart';
import 'core_components.dart';
import 'image_view.dart';
import 'input_error.dart';
import 'nested.dart';
import 'registry.dart';

extension Choosing on Node {
  List<Node> get options => [
    for (final child in element.children)
      if (child.tag == 'option') at(child),
  ];
  String get optionValue => string('value') ?? '';
  String get optionLabel => string('label') ?? optionValue;

  bool isChosen(Node option) => element.valuesOf(value).contains(option.optionValue);
  bool allows(String option) => !isDisabled && element.allows(option, value);
  void toggle(Node option) {
    final next = element.toggling(option.optionValue, value);
    if (next != null) enter(next, delay: element.tag == 'multi-picker' ? Node.typingDelay : Duration.zero);
  }

  /// The picture of an option, or its icon.
  Widget? picture(BuildContext context, {bool isSmall = false, Color? color}) {
    final icon = this.icon('icon');
    final scheme = Theme.of(context).colorScheme;
    if (string('image') == null) {
      return icon == null ? null : Icon(icon, size: isSmall ? 18 : null, color: color ?? scheme.primary);
    }
    return SizedBox.square(
      dimension: isSmall ? 24 : 40,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isSmall ? 12 : 8),
        child: RemoteImage(
          url('image'),
          placeholder: (_, {required hasFailed}) => ColoredBox(color: scheme.surfaceContainerHighest),
        ),
      ),
    );
  }

  Widget? get detail => switch (string('detail')) {
    final detail? => Text(detail),
    null => null,
  };
}

/// All options of a picker as chips or cards. They are radio buttons or checkboxes, for the keyboard and
/// screen readers.
class ChoicesView extends StatelessWidget {
  const ChoicesView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final isChips = node.string('style') == 'chips';
    final label = node.string('label');
    final choices = [for (final option in node.options) _Choice(node, option, isChip: isChips)];
    return RadioGroup<String>(
      groupValue: node.value,
      onChanged: (value) {
        final option = node.options.where((each) => each.optionValue == value).firstOrNull;
        if (option != null) node.toggle(option);
      },
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: label,
        child: Padding(
          padding: rowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (label != null)
                ExcludeSemantics(
                  child: Dimmed(
                    isDisabled: node.isDisabled,
                    child: Text(label, style: Theme.of(context).textTheme.titleSmall),
                  ),
                ),
              if (isChips) Wrap(spacing: 8, runSpacing: 8, children: choices) else ...choices,
              ?ErrorText.of(node),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatefulWidget {
  const _Choice(this.node, this.option, {required this.isChip});
  final Node node;
  final Node option;
  final bool isChip;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Choice(:node, :option) = widget;
    final isEnabled = node.allows(option.optionValue);
    if (node.element.tag == 'multi-picker') {
      final isChosen = node.isChosen(option);
      return Semantics(
        container: true,
        checked: isChosen,
        enabled: isEnabled,
        child: Dimmed(
          isDisabled: !isEnabled,
          child: InkWell(
            onTap: isEnabled ? () => node.toggle(option) : null,
            borderRadius: _corners,
            child: _look(context, isChosen: isChosen),
          ),
        ),
      );
    }
    return MergeSemantics(
      child: RawRadio<String>(
        value: option.optionValue,
        groupRegistry: RadioGroup.maybeOf<String>(context),
        enabled: isEnabled,
        toggleable: false,
        autofocus: false,
        focusNode: _focus,
        mouseCursor: WidgetStateMouseCursor.clickable,
        builder: (context, state) => Dimmed(
          isDisabled: !isEnabled,
          child: _look(
            context,
            isChosen: state.states.contains(WidgetState.selected),
            isFocused: state.states.contains(WidgetState.focused),
          ),
        ),
      ),
    );
  }

  BorderRadius get _corners => BorderRadius.circular(widget.isChip ? 20 : 16);

  Widget _look(BuildContext context, {required bool isChosen, bool isFocused = false}) {
    final _Choice(:option, :isChip) = widget;
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final check = Icon(option.iconNamed('check'), size: isChip ? 18 : null, color: colorScheme.primary);
    final color = isChosen ? colorScheme.primary : colorScheme.onSurface;
    final hasPicture = !isChip || !isChosen || option.string('image') != null;
    final picture = hasPicture
        ? option.picture(context, isSmall: isChip, color: isChip ? color : null)
        : null;
    final text = Text(
      option.optionLabel,
      style: isChip ? textTheme.labelLarge?.copyWith(color: color) : textTheme.bodyLarge,
    );
    final detail = switch (option.detail) {
      final detail? => DefaultTextStyle.merge(
        style: (isChip ? textTheme.labelLarge : textTheme.bodyMedium)?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
        child: detail,
      ),
      null => null,
    };
    return Ink(
      decoration: BoxDecoration(
        color: isChosen
            ? colorScheme.primary.withValues(alpha: 0.12)
            : isFocused
            ? colorScheme.onSurface.withValues(alpha: 0.08)
            : null,
        border: Border.all(
          color: isChosen || isFocused ? colorScheme.primary : colorScheme.outlineVariant,
          width: isChosen ? 2 : 1,
        ),
        borderRadius: _corners,
      ),
      padding: EdgeInsets.symmetric(horizontal: isChip ? 12 : 16, vertical: isChip ? 8 : 12),
      child: Row(
        mainAxisSize: isChip ? MainAxisSize.min : MainAxisSize.max,
        spacing: isChip ? 6 : 16,
        children: isChip
            ? [if (isChosen) check, ?picture, Flexible(child: text), ?detail]
            : [
                ?picture,
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, ?detail]),
                ),
                if (isChosen) check,
              ],
      ),
    );
  }
}
