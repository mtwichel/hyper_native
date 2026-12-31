import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import '../core/slot.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'input_error.dart';
import 'nested.dart';
import 'registry.dart';
import 'selected.dart';
import 'warning.dart';

class ItemComponent extends StatelessWidget {
  const ItemComponent(this.node, {super.key});
  final Node node;

  List<Element> _edge(String tag) => [
    for (final child in node.element.children)
      if (child.tag == tag && keyed(child.children).isNotEmpty) ...child.children,
  ];

  void _warn() {
    for (final Element(:tag) in node.element.children) {
      if (parts.contains(tag) || tag == 'leading' || tag == 'trailing') continue;
      warn(
        '<item> ignores <$tag>. Put it in <leading> or <trailing>, or register the whole row as a component.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _warn();
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final muted = textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant);
    final quiet = node.string('tone') == 'secondary' ? colorScheme.onSurfaceVariant : null;
    final leading = _edge('leading');
    final trailing = _edge('trailing');
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        // Outside a list, what it is in has the padding at the sides.
        padding: EdgeInsets.symmetric(horizontal: node.isRow ? rowPadding.left : 0),
        child: Row(
          spacing: 16,
          children: [
            if (leading.isNotEmpty)
              ConstrainedBox(constraints: const BoxConstraints(minWidth: 24), child: ItemEdge(leading, node)),
            if (node.icon('icon') case final icon?) Icon(icon, color: quiet ?? colorScheme.primary),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: rowPadding.top),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.string('title') ?? '',
                      style: textTheme.bodyLarge?.copyWith(
                        color: node.isSelected ? colorScheme.primary : quiet,
                        fontWeight: node.isSelected ? FontWeight.w600 : null,
                      ),
                    ),
                    if (node.string('subtitle') case final subtitle?) Text(subtitle, style: muted),
                  ],
                ),
              ),
            ),
            if (node.isBusy)
              const SizedBox.square(dimension: 20, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
            else if (node.string('detail') case final detail?)
              Text(detail, style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant)),
            if (node.isSelected) Checkmark(node),
            if (trailing.isNotEmpty) ItemEdge(trailing, node),
          ],
        ),
      ),
    );
    // A control in it is read by itself.
    if (holdsControl(context, node.element)) return Semantics(container: true, child: row);
    // One that can be tapped is read as a whole already.
    return node.element.isTappable ? row : MergeSemantics(child: row);
  }
}

/// What is in an item's `<leading>` or `<trailing>`.
class ItemEdge extends StatelessWidget {
  const ItemEdge(this.elements, this.node, {super.key});
  final List<Element> elements;
  final Node node;

  /// Outside an item, these inputs have their error next to their label.
  Widget _withError(Element element) {
    final view = ElementView(element, node.screen);
    final isCompact = switch (element.tag) {
      'toggle' || 'stepper' => true,
      'picker' => element['style'] != 'inline' && element['style'] != 'segmented',
      _ => false,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [view, if (isCompact) ?ErrorText.of(node.at(element))],
    );
  }

  @override
  Widget build(BuildContext context) => _Compact(
    child: RowScope(
      isRow: false,
      child: Padding(
        // Less than the text has, so that a button makes the row no higher.
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            for (final (key, element) in keyed(elements))
              ConstrainedBox(
                key: ValueKey(key),
                constraints: switch (element.tag) {
                  'image' => const BoxConstraints.tightFor(width: 40),
                  'progress' when element['value'] != null => const BoxConstraints.tightFor(width: 80),
                  // What fills any width would leave none for the title.
                  _ => const BoxConstraints(maxWidth: 160),
                },
                child: _withError(element),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Whether there is only room for a component's own size, as in an `item`.
bool isCompact(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Compact>() != null;

class _Compact extends InheritedWidget {
  const _Compact({required super.child});

  @override
  bool updateShouldNotify(_Compact old) => false;
}

// The row says what these inputs are for, so their labels are only read aloud.

class CompactToggle extends StatelessWidget {
  const CompactToggle(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: node.string('label'),
      child: Switch.adaptive(
        value: node.value == 'true',
        onChanged: node.isDisabled ? null : (isOn) => node.value = '$isOn',
      ),
    ),
  );
}
