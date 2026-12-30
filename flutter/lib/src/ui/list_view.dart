import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/slot.dart';
import 'buttons.dart';
import 'element_view.dart';
import 'registry.dart';
import 'screen_view.dart';

sealed class _Line {
  const _Line(this.key);
  final String key;
}

class _Label extends _Line {
  const _Label(super.key, this.text, {required this.isHeader});
  final String text;
  final bool isHeader;
}

class _Row extends _Line {
  const _Row(super.key, this.element, {required this.isFirst, required this.isLast});
  final Element element;
  final bool isFirst;
  final bool isLast;
}

/// Sections as rounded groups with a small gap between rows.
class ListComponent extends StatelessWidget {
  const ListComponent(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final lines = _lines(node.element);
    final indexes = {for (final (index, line) in lines.indexed) line.key: index};
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding:
          EdgeInsets.fromLTRB(16, 4, 16, BottomSpace.of(context)) +
          MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
      itemCount: lines.length,
      findChildIndexCallback: (key) => indexes[(key as ValueKey<String>).value],
      itemBuilder: (context, index) => KeyedSubtree(
        key: ValueKey(lines[index].key),
        child: switch (lines[index]) {
          final _Label label => _label(context, label),
          final _Row row => _row(context, row),
        },
      ),
    );
  }

  static List<_Line> _lines(Element list) {
    List<_Row> rows(String prefix, List<(String, Element)> elements) => [
      for (final (index, (key, element)) in elements.indexed)
        _Row('$prefix$key', element, isFirst: index == 0, isLast: index == elements.length - 1),
    ];
    final lines = <_Line>[];
    // Rows outside a section form groups of their own.
    var loose = <(String, Element)>[];
    void flush() {
      lines.addAll(rows('', loose));
      loose = [];
    }

    for (final (key, element) in keyed(list.children)) {
      if (isEmptySection(element)) continue;
      if (element.tag != 'section') {
        loose.add((key, element));
        continue;
      }
      flush();
      final header = element['header'];
      // Without a header, an empty one keeps the groups apart.
      if (header != null || lines.isNotEmpty) {
        lines.add(_Label('$key/header', header ?? '', isHeader: header != null));
      }
      lines.addAll(rows('$key/', keyed(element.children)));
      if (element['footer'] case final footer?) {
        lines.add(_Label('$key/footer', footer, isHeader: false));
      }
    }
    flush();
    return lines;
  }

  Widget _label(BuildContext context, _Label label) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, label.isHeader ? 16 : 8, 12, 8),
      child: Text(
        label.text,
        style: label.isHeader
            ? textTheme.titleSmall?.copyWith(color: colorScheme.primary)
            : textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }

  Widget _row(BuildContext context, _Row row) {
    final ThemeData(:colorScheme, :brightness) = Theme.of(context);
    // In either mode, a row is lighter than what is behind it.
    final isDark = brightness == Brightness.dark;
    final top = Radius.circular(row.isFirst ? 20 : 4);
    final bottom = Radius.circular(row.isLast ? 20 : 4);
    final shape = BorderRadius.vertical(top: top, bottom: bottom);
    return Padding(
      padding: EdgeInsets.only(bottom: row.isLast ? 0 : 2),
      child: ClipRRect(
        borderRadius: shape,
        child: _Swipeable(
          row.element,
          node,
          child: Material(
            color: isDark ? colorScheme.surfaceContainerHigh : colorScheme.surfaceContainerLowest,
            borderRadius: shape,
            clipBehavior: Clip.antiAlias,
            child: RowScope(
              isRow: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: ElementView(row.element, node.screen),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A full swipe runs an edge's first action. Screen readers offer them all.
class _Swipeable extends StatelessWidget {
  const _Swipeable(this.row, this.list, {required this.child});
  final Element row;
  final Node list;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final groups = row.children.where((child) => child.tag == 'swipe-actions');
    if (groups.isEmpty) return child;
    List<Node> actions({required bool leading}) => [
      for (final group in groups)
        if ((group['edge'] == 'leading') == leading)
          for (final action in drawn(group.children)) list.at(action),
    ];
    final start = actions(leading: true);
    final end = actions(leading: false);
    return Semantics(
      customSemanticsActions: {
        for (final action in [...start, ...end]) CustomSemanticsAction(label: action.label): action.perform,
      },
      child: Dismissible(
        key: ValueKey(row.uid),
        direction: switch ((start.isEmpty, end.isEmpty)) {
          (false, false) => DismissDirection.horizontal,
          (false, true) => DismissDirection.startToEnd,
          (true, false) => DismissDirection.endToStart,
          (true, true) => DismissDirection.none,
        },
        confirmDismiss: (direction) async {
          (direction == DismissDirection.startToEnd ? start : end).first.perform();
          // The row leaves only when the server says so.
          return false;
        },
        background: _background(context, start.firstOrNull ?? end.firstOrNull, isStart: start.isNotEmpty),
        secondaryBackground: start.isEmpty || end.isEmpty
            ? null
            : _background(context, end.first, isStart: false),
        child: child,
      ),
    );
  }

  Widget _background(BuildContext context, Node? action, {required bool isStart}) {
    if (action == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final color = action.isDestructive ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    final icon = action.icon('icon');
    return Container(
      color: action.isDestructive ? scheme.errorContainer : scheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      alignment: isStart ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: icon == null ? Text(action.label, style: TextStyle(color: color)) : Icon(icon, color: color),
    );
  }
}
