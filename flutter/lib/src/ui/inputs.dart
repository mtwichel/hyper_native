import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/options.dart';
import '../core/phone.dart';
import 'core_components.dart';
import 'input_error.dart';
import 'choices.dart';
import 'item.dart';
import 'nested.dart';
import 'registry.dart';
import 'suggestions.dart';
import 'text_hints.dart';

class TextFieldView extends StatefulWidget {
  const TextFieldView(this.node, {super.key, this.isArea = false});
  final Node node;

  /// Whether it holds several lines, and grows with them.
  final bool isArea;

  @override
  State<TextFieldView> createState() => _TextFieldViewState();
}

class _TextFieldViewState extends State<TextFieldView> {
  late final _controller = TextEditingController(text: _shown);

  bool get _isPhone => !widget.isArea && widget.node.element.isPhone;
  String? get _country => widget.node.string('country');
  String get _shown => _isPhone ? shownPhone(widget.node.value, _country) : widget.node.value;

  /// Whether the user is typing, rather than done with it.
  bool _isSuggesting = false;

  @override
  void didUpdateWidget(TextFieldView old) {
    super.didUpdateWidget(old);
    // The server may have sent another value.
    final value = _isPhone ? sentPhone(_controller.text, _country) : _controller.text;
    if (value != widget.node.value) _controller.text = _shown;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final isArea = widget.isArea;
    final hints = TextHints(node, isArea: isArea);
    final minLines = isArea ? max(1, node.integer('min-lines') ?? 3) : 1;
    final label = node.string('label');
    final placeholder = node.string('placeholder');
    final field = Padding(
      padding: isCompact(context)
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: TextField(
        controller: _controller,
        enabled: !node.isDisabled,
        onChanged: (text) {
          setState(() => _isSuggesting = true);
          node.enter(_isPhone ? sentPhone(text, _country) : text, delay: Node.typingDelay);
        },
        minLines: minLines,
        maxLines: isArea ? max(minLines, node.integer('max-lines') ?? 8) : 1,
        obscureText: hints.kind == 'password',
        autofocus: node.boolean('autofocus'),
        autocorrect: hints.autocorrect,
        textCapitalization: hints.capitalization,
        autofillHints: hints.autofill,
        inputFormatters: hints.formatters,
        keyboardType: hints.keyboard,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label ?? placeholder,
          alignLabelWithHint: isArea,
          hintText: label == null ? null : placeholder,
          errorText: node.string('error'),
        ),
      ),
    );
    if (isArea) return field;
    final suggestions = _isSuggesting ? node.element.suggestions(node.value) : const <Option>[];
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      // Also true while the focus is on a suggestion.
      onFocusChange: (hasFocus) {
        if (!hasFocus) setState(() => _isSuggesting = false);
      },
      // With a mouse, the field would lose the focus before the click on a suggestion counts.
      child: TextFieldTapRegion(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field,
            if (suggestions.isNotEmpty)
              Suggestions(
                suggestions,
                onChoose: (option) {
                  setState(() => _isSuggesting = false);
                  node.chooseOption(option);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class ToggleView extends StatelessWidget {
  const ToggleView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => isCompact(context)
      ? CompactToggle(node)
      : SwitchListTile.adaptive(
          title: Text(node.string('label') ?? ''),
          subtitle: ErrorText.of(node),
          value: node.value == 'true',
          onChanged: node.isDisabled ? null : (isOn) => node.value = '$isOn',
        );
}

class PickerView extends StatelessWidget {
  const PickerView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme) = Theme.of(context);
    final label = node.string('label') ?? '';
    final options = node.options;
    switch (node.string('style')) {
      case 'chips' || 'cards':
        return ChoicesView(node);
      case 'segmented':
        return Padding(
          padding: rowPadding,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: [
                    for (final option in options)
                      ButtonSegment(
                        value: option.optionValue,
                        label: Text(option.optionLabel),
                        enabled: !option.isDisabled,
                      ),
                  ],
                  selected: {node.value},
                  showSelectedIcon: false,
                  onSelectionChanged: node.isDisabled ? null : (selected) => node.value = selected.single,
                ),
                ?ErrorText.of(node),
              ],
            ),
          ),
        );
      case 'inline':
        return RadioGroup<String>(
          groupValue: node.value,
          onChanged: (value) => node.value = value ?? '',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label.isNotEmpty)
                Padding(
                  padding: rowPadding,
                  child: Dimmed(
                    isDisabled: node.isDisabled,
                    child: Text(label, style: textTheme.titleSmall),
                  ),
                ),
              for (final option in options)
                RadioListTile<String>(
                  value: option.optionValue,
                  enabled: node.allows(option.optionValue),
                  title: Text(option.optionLabel),
                  subtitle: option.detail,
                  secondary: option.picture(context),
                ),
              if (ErrorText.of(node) case final error?) Padding(padding: rowPadding, child: error),
            ],
          ),
        );
      default:
        final current = options.where(node.isChosen).firstOrNull?.optionLabel ?? '';
        return PopupMenuButton<String>(
          tooltip: '',
          enabled: !node.isDisabled,
          useRootNavigator: true,
          initialValue: node.value,
          // Under the value, which is at the end of the row.
          position: PopupMenuPosition.under,
          onSelected: (value) => node.value = value,
          itemBuilder: (_) => [
            for (final option in options)
              PopupMenuItem(
                value: option.optionValue,
                enabled: !option.isDisabled,
                child: option.icon('icon') == null && option.detail == null
                    ? Text(option.optionLabel)
                    : Row(
                        spacing: 12,
                        children: [
                          if (option.icon('icon') case final icon?) Icon(icon),
                          Expanded(child: Text(option.optionLabel)),
                          ?option.detail,
                        ],
                      ),
              ),
          ],
          child: isCompact(context)
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    current,
                    semanticsLabel: '$label, $current',
                    style: textTheme.bodyLarge?.copyWith(color: valueColor(context, node)),
                  ),
                )
              : ListTile(
                  enabled: !node.isDisabled,
                  title: Text(label),
                  subtitle: ErrorText.of(node),
                  trailing: Text(
                    current,
                    style: textTheme.bodyLarge?.copyWith(color: valueColor(context, node)),
                  ),
                ),
        );
    }
  }
}

class StepperView extends StatelessWidget {
  const StepperView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final value = int.tryParse(node.value) ?? 0;
    final label = node.string('label') ?? '';
    final max = node.integer('max');
    final steps = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          onPressed: !node.isDisabled && value > (node.integer('min') ?? 0)
              ? () => node.value = '${value - 1}'
              : null,
          tooltip: node.words.decrease(label),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 36,
          child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        ),
        IconButton.filledTonal(
          onPressed: !node.isDisabled && (max == null || value < max)
              ? () => node.value = '${value + 1}'
              : null,
          tooltip: node.words.increase(label),
          icon: const Icon(Icons.add),
        ),
      ],
    );
    if (isCompact(context)) return steps;
    return ListTile(
      enabled: !node.isDisabled,
      title: Text(label),
      subtitle: ErrorText.of(node),
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      trailing: steps,
    );
  }
}
