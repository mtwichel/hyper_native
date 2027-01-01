import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import 'registry.dart';

extension Selectable on Node {
  /// For the control that a screen reader finds. Null if it can't be chosen.
  bool? get selection => element['selected'] == null && !element.selectsItself ? null : isSelected;
}

/// Shows that something is chosen without a color. Read aloud only where no control says so already.
class Checkmark extends StatelessWidget {
  const Checkmark(this.node, {super.key, this.size, this.color});
  final Node node;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
    node.iconNamed('check'),
    size: size,
    color: color ?? Theme.of(context).colorScheme.primary,
    semanticLabel: node.element.isTappable ? null : node.words.selected,
  );
}
