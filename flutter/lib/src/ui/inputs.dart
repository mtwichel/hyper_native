import 'package:material_ui/material_ui.dart' hide Element;

import 'core_components.dart';
import 'item.dart';
import 'registry.dart';

class TextFieldView extends StatefulWidget {
  const TextFieldView(this.node, {super.key});
  final Node node;

  @override
  State<TextFieldView> createState() => _TextFieldViewState();
}

class _TextFieldViewState extends State<TextFieldView> {
  late final _controller = TextEditingController(text: widget.node.value);

  @override
  void didUpdateWidget(TextFieldView old) {
    super.didUpdateWidget(old);
    // The server may have sent another value.
    if (_controller.text != widget.node.value) _controller.text = widget.node.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final kind = node.string('kind');
    final label = node.string('label');
    final placeholder = node.string('placeholder');
    return Padding(
      padding: isCompact(context)
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: TextField(
        controller: _controller,
        onChanged: (text) => node.enter(text, delay: const Duration(milliseconds: 300)),
        obscureText: kind == 'password',
        autocorrect: kind != 'email' && kind != 'password',
        keyboardType: switch (kind) {
          'email' => TextInputType.emailAddress,
          'number' => const TextInputType.numberWithOptions(decimal: true),
          _ => TextInputType.text,
        },
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label ?? placeholder,
          hintText: label == null ? null : placeholder,
          errorText: node.string('error'),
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
          value: node.value == 'true',
          onChanged: (isOn) => node.value = '$isOn',
        );
}

class PickerView extends StatelessWidget {
  const PickerView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final label = node.string('label') ?? '';
    final options = [
      for (final option in node.element.children)
        if (option.tag == 'option') (option['value'] ?? '', option['label'] ?? ''),
    ];
    switch (node.string('style')) {
      case 'segmented':
        return Padding(
          padding: rowPadding,
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: [for (final (value, text) in options) ButtonSegment(value: value, label: Text(text))],
              selected: {node.value},
              showSelectedIcon: false,
              onSelectionChanged: (selected) => node.value = selected.single,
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
                  child: Text(label, style: textTheme.titleSmall),
                ),
              for (final (value, text) in options) RadioListTile<String>(value: value, title: Text(text)),
            ],
          ),
        );
      default:
        final current = options.where((option) => option.$1 == node.value).firstOrNull?.$2 ?? '';
        return PopupMenuButton<String>(
          tooltip: '',
          useRootNavigator: true,
          initialValue: node.value,
          // Under the value, which is at the end of the row.
          position: PopupMenuPosition.under,
          onSelected: (value) => node.value = value,
          itemBuilder: (_) => [
            for (final (value, text) in options) PopupMenuItem(value: value, child: Text(text)),
          ],
          child: isCompact(context)
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    current,
                    semanticsLabel: '$label, $current',
                    style: textTheme.bodyLarge?.copyWith(color: colorScheme.primary),
                  ),
                )
              : ListTile(
                  title: Text(label),
                  trailing: Text(current, style: textTheme.bodyLarge?.copyWith(color: colorScheme.primary)),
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
          onPressed: value > (node.integer('min') ?? 0) ? () => node.value = '${value - 1}' : null,
          tooltip: 'Decrease $label',
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 36,
          child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        ),
        IconButton.filledTonal(
          onPressed: max == null || value < max ? () => node.value = '${value + 1}' : null,
          tooltip: 'Increase $label',
          icon: const Icon(Icons.add),
        ),
      ],
    );
    if (isCompact(context)) return steps;
    return ListTile(
      title: Text(label),
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      trailing: steps,
    );
  }
}
