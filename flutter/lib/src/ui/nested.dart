import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import '../core/open_sections.dart';
import '../core/slot.dart';
import 'registry.dart';

/// Whether an element has taps of its own, given whether its component [handlesTaps].
bool isControl(Element element, {required bool handlesTaps}) => switch (element.tag) {
  // It handles them only if it has something to do.
  'chip' => element.isTappable,
  'image' => element.isTappable || handlesTaps || element['zoom'] == 'true',
  'video' => element.isTappable || handlesTaps || element['controls'] != 'none',
  'section' => element.isTappable || handlesTaps || isCollapsible(element),
  _ => element.isTappable || handlesTaps,
};

/// Whether something inside an element has taps of its own.
bool holdsControl(BuildContext context, Element element) {
  final registry = HyperScope.of(context).registry;
  bool holds(Element element) => element.children.any((child) {
    if (child.tag == 'fallback') return registry.lookUp(element.tag) == null && holds(child);
    if (parts.contains(child.tag)) return false;
    return isControl(child, handlesTaps: registry.lookUp(child.tag)?.handlesTaps ?? false) || holds(child);
  });
  return holds(element);
}

/// Makes the whole of a component a control, in which others keep their own taps.
class TapArea extends StatelessWidget {
  const TapArea({super.key, required this.onTap, this.radius, required this.child});
  final VoidCallback? onTap;

  /// The corners of what a tap lights up.
  final BorderRadius? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: radius,
      child: _InControl(child: child),
    ),
  );
}

/// A control that may be inside another one. Then a tap on it never reaches the outer one, not even
/// while it is disabled, and a screen reader finds it by itself.
class OwnTaps extends StatelessWidget {
  const OwnTaps({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<_InControl>() == null) return child;
    return Semantics(
      container: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () {},
        child: child,
      ),
    );
  }
}

class _InControl extends InheritedWidget {
  const _InControl({required super.child});

  @override
  bool updateShouldNotify(_InControl old) => false;
}
