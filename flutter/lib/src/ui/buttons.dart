import 'package:material_ui/material_ui.dart' hide Element;

import '../core/slot.dart';
import 'bars.dart';
import 'element_view.dart';
import 'item.dart';
import 'registry.dart';

extension ButtonState on Node {
  bool get isEnabled => !isDisabled && !isBusy;
  bool get isDestructive => string('role') == 'destructive';
  String get label => string('label') ?? '';
}

/// A button or menu in the app bar. [closes] makes one without an icon into Android's X.
class ToolbarButton extends StatelessWidget {
  const ToolbarButton(this.node, {super.key, this.closes = false});
  final Node node;
  final bool closes;

  @override
  Widget build(BuildContext context) => BarButton(child: _build(context));

  Widget _build(BuildContext context) {
    final icon = node.icon('icon') ?? (closes ? Icons.close : null);
    final onPressed = node.isEnabled ? node.perform : null;
    if (node.element.tag == 'menu') {
      return OverflowMenu(node.label, icon ?? Icons.adaptive.more, [
        for (final item in drawn(node.element.children)) node.at(item),
      ], isEnabled: !node.isDisabled);
    }
    if (node.element.tag != 'button') return OnBar(child: ElementView(node.element, node.screen));
    if (icon == null) {
      return TextButton(onPressed: onPressed, child: Text(node.label, maxLines: 1, softWrap: false));
    }
    final badge = node.string('badge');
    return Tooltip(
      message: node.label,
      // The icon says it, along with the badge.
      excludeFromSemantics: true,
      child: IconButton(
        onPressed: onPressed,
        icon: Semantics(
          label: [node.label, ?badge].join(', '),
          excludeSemantics: true,
          child: Badge(isLabelVisible: badge != null, label: Text(badge ?? ''), child: Icon(icon)),
        ),
      ),
    );
  }
}

class OverflowMenu extends StatelessWidget {
  const OverflowMenu(this.label, this.icon, this.items, {super.key, this.isEnabled = true});
  final String label;
  final IconData icon;
  final List<Node> items;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) => PopupMenuButton<Node>(
    tooltip: label,
    icon: Icon(icon),
    enabled: isEnabled,
    // Where the back button closes it.
    useRootNavigator: true,
    onSelected: (item) => item.perform(),
    itemBuilder: (context) => [
      // A menu inside a menu becomes part of it.
      for (final item in items)
        if (item.element.tag == 'menu')
          for (final inner in drawn(item.element.children)) _item(context, item.at(inner))
        else
          _item(context, item),
    ],
  );

  PopupMenuItem<Node> _item(BuildContext context, Node item) {
    final color = item.isDestructive ? Theme.of(context).colorScheme.error : null;
    return PopupMenuItem(
      value: item,
      enabled: item.isEnabled,
      child: Row(
        spacing: 12,
        children: [
          if (item.icon('icon') case final icon?) Icon(icon, color: color),
          Flexible(
            child: Text(item.label, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }
}

class ButtonView extends StatelessWidget {
  const ButtonView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onPressed = node.isEnabled ? node.perform : null;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        if (node.icon('icon') case final icon?) Icon(icon, size: 18),
        Flexible(child: Text(node.label)),
        if (node.string('badge') case final badge?) Badge(label: Text(badge)),
      ],
    );
    return switch (node.string('style')) {
      'primary' => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: isCompact(context) ? null : const Size.fromHeight(48),
          backgroundColor: node.isDestructive ? scheme.error : null,
          foregroundColor: node.isDestructive ? scheme.onError : null,
        ),
        child: label,
      ),
      'secondary' => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: FilledButton.tonal(onPressed: onPressed, child: label),
      ),
      'outlined' => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: OutlinedButton(
          onPressed: onPressed,
          style: node.isDestructive
              ? OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: node.isEnabled ? BorderSide(color: scheme.error) : null,
                )
              : null,
          child: label,
        ),
      ),
      _ => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: TextButton(
          onPressed: onPressed,
          style: node.isDestructive ? TextButton.styleFrom(foregroundColor: scheme.error) : null,
          child: label,
        ),
      ),
    };
  }
}
