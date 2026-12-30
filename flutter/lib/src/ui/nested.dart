import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import 'element_view.dart';
import 'registry.dart';

/// Whether something inside an element has taps of its own.
bool holdsControl(BuildContext context, Element element) {
  final registry = HyperScope.of(context).registry;
  bool holds(Element element) => element.children.any((child) {
    if (child.tag == 'fallback') return registry.lookUp(element.tag) == null && holds(child);
    if (parts.contains(child.tag)) return false;
    return child.isTappable || (registry.lookUp(child.tag)?.handlesTaps ?? false) || holds(child);
  });
  return holds(element);
}

/// Makes the whole of a component a control, in which others keep their own taps.
class TapArea extends StatelessWidget {
  const TapArea({super.key, required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: InkWell(
      onTap: onTap,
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
