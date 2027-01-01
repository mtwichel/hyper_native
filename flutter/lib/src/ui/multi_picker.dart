import 'package:material_ui/material_ui.dart' hide Element;

import '../core/options.dart';
import 'core_components.dart';
import 'choices.dart';
import 'input_error.dart';
import 'nested.dart';
import 'registry.dart';

extension on Node {
  List<String> get chosen => element.valuesOf(value);
  bool get isFull => chosen.length >= (integer('max') ?? double.infinity);

  void choose(String option, {required bool isOn}) {
    if (!allows(option)) return;
    final others = chosen.where((each) => each != option);
    enter([...others, if (isOn) option].join('\n'), delay: Node.typingDelay);
  }
}

/// Chips for what is chosen, and a button that opens the list.
class MultiPickerView extends StatefulWidget {
  const MultiPickerView(this.node, {super.key});
  final Node node;

  @override
  State<MultiPickerView> createState() => _MultiPickerViewState();
}

class _MultiPickerViewState extends State<MultiPickerView> with AutomaticKeepAliveClientMixin {
  /// For the open list, which is a route of its own.
  late final _node = ValueNotifier(widget.node);
  bool _isOpen = false;

  // The keyboard makes the list behind this one shorter, which could end the row that this belongs to.
  @override
  bool get wantKeepAlive => _isOpen;

  @override
  void didUpdateWidget(MultiPickerView old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.value = widget.node;
    });
  }

  Future<void> _open() async {
    _isOpen = true;
    updateKeepAlive();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Choices(_node),
    );
    _isOpen = false;
    if (mounted) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final node = widget.node;
    if (const {'chips', 'cards'}.contains(node.string('style'))) return ChoicesView(node);
    final options = node.element.options;
    return Padding(
      padding: rowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Dimmed(
              isDisabled: node.isDisabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (node.string('label') case final label?)
                    Text(label, style: Theme.of(context).textTheme.bodyLarge),
                  ?ErrorText.of(node),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final value in node.chosen)
                if (options.where((option) => option.value == value).firstOrNull?.label ?? value
                    case final label)
                  InputChip(
                    isEnabled: node.allows(value),
                    label: Text(label),
                    onDeleted: () => node.choose(value, isOn: false),
                    deleteButtonTooltipMessage: node.words.remove(label),
                  ),
            ],
          ),
          TextButton(
            onPressed: node.isDisabled ? null : _open,
            child: Text(node.string('placeholder') ?? node.words.choose),
          ),
        ],
      ),
    );
  }
}

class _Choices extends StatefulWidget {
  const _Choices(this.node);
  final ValueNotifier<Node> node;

  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(Node node) {
    final custom = node.element.customValue(_text.text, node.chosen);
    if (custom == null || node.isFull) return;
    _text.clear();
    _focus.requestFocus();
    node.choose(custom, isOn: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.node, _text]),
    builder: (context, _) {
      final node = widget.node.value;
      final (chosen, isFull, isSearch) = (node.chosen, node.isFull, node.boolean('search'));
      final custom = node.element.customValue(_text.text, chosen);
      final options = [
        for (final (index, option) in node.element.options.indexed)
          if (!isSearch || option.contains(_text.text)) node.options[index],
      ];
      return Padding(
        // Above the keyboard.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              title: Text(node.string('label') ?? '', style: Theme.of(context).textTheme.titleLarge),
              trailing: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(MaterialLocalizations.of(context).okButtonLabel),
              ),
            ),
            if (isSearch || node.boolean('custom'))
              Padding(
                padding: rowPadding,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  onSubmitted: (_) => _add(node),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: isSearch ? node.words.search : node.words.add,
                  ),
                ),
              ),
            if (custom != null)
              TextButton(
                onPressed: isFull ? null : () => _add(node),
                child: Text(node.words.addValue(custom)),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options[index];
                  final value = option.optionValue;
                  final isOn = chosen.contains(value);
                  return CheckboxListTile(
                    title: Text(option.optionLabel),
                    subtitle: option.detail,
                    secondary: option.picture(context),
                    value: isOn,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: !node.allows(value) ? null : (isOn) => node.choose(value, isOn: isOn!),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
