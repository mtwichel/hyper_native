import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/slot.dart';
import 'element_view.dart';
import 'registry.dart';

class EmptyView extends StatelessWidget {
  const EmptyView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    // Whatever comes before the first button takes the icon's place, and the rest goes below the words.
    final children = node.element.children;
    final before = children.takeWhile((child) => drawn([child]).firstOrNull?.tag != 'button').toList();
    final picture = drawn(before).isEmpty ? const <Element>[] : before;
    final actions = children.sublist(before.length);
    Widget group(List<Element> elements, {required double width}) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Column(spacing: 8, children: buildElements(elements, node.screen)),
    );
    final content = Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          if (picture.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: group(picture, width: 240))
          else if (node.icon('icon') case final icon?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Icon(icon, size: 48, color: colorScheme.onSurfaceVariant),
            ),
          Semantics(
            header: true,
            child: Text(node.string('title') ?? '', style: textTheme.titleLarge, textAlign: TextAlign.center),
          ),
          if (node.string('message') case final message?)
            Text(
              message,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          if (actions.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: group(actions, width: 360)),
        ],
      ),
    );
    return RowScope(
      isRow: false,
      child: TextAlignScope(
        TextAlign.center,
        child: LayoutBuilder(
          // Scrolls when it fills a screen, so that pulling to refresh works.
          builder: (context, constraints) => constraints.hasBoundedHeight
              ? SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                      minWidth: constraints.maxWidth,
                    ),
                    child: content,
                  ),
                )
              : SizedBox(width: double.infinity, child: content),
        ),
      ),
    );
  }
}
