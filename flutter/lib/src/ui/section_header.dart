import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/navigation.dart';

/// The header of a collapsible section, which opens and closes it.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.section, this.screen, {super.key, this.style});
  final Element section;
  final Screen screen;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final isOpen = screen.sections.isOpen(section);
    return MergeSemantics(
      child: Semantics(
        header: true,
        button: true,
        expanded: isOpen,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => screen.update(() => screen.sections.toggle(section)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(child: Text(section['header'] ?? '', style: style)),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(Icons.expand_more, color: style?.color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
