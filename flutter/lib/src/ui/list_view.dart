import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/list_part.dart';
import '../core/navigation.dart';
import '../core/open_sections.dart';
import '../core/slot.dart';
import 'buttons.dart';
import 'element_view.dart';
import 'grid_view.dart';
import 'registry.dart';
import 'screen_view.dart';
import 'section_header.dart';
import 'warning.dart';

sealed class _Line {
  const _Line(this.key);
  final String key;
}

class _Content extends _Line {
  const _Content(super.key, this.element, {required this.followsRows, required this.isAtEnd});
  final Element element;
  final bool followsRows;

  /// Whether it is the last thing in a screen without a list.
  final bool isAtEnd;
}

class _Label extends _Line {
  const _Label(super.key, this.text, {required this.isHeader});
  final String text;
  final bool isHeader;
}

class _Header extends _Line {
  const _Header(super.key, this.section);
  final Element section;
}

class _Row extends _Line {
  const _Row(super.key, this.element, {required this.isFirst, required this.isLast, required this.isPlain});
  final Element element;
  final bool isFirst;
  final bool isLast;
  final bool isPlain;
}

class _Cards extends _Line {
  const _Cards(
    super.key,
    this.cards, {
    required this.columns,
    required this.spacing,
    required this.followsRows,
    required this.isLast,
  });
  final Cards cards;
  final int columns;
  final double spacing;
  final bool followsRows;
  final bool isLast;
}

/// In either mode, a row is lighter than what is behind it.
Color rowColor(BuildContext context) {
  final ThemeData(:colorScheme, :brightness) = Theme.of(context);
  return brightness == Brightness.dark
      ? colorScheme.surfaceContainerHigh
      : colorScheme.surfaceContainerLowest;
}

/// [width] is what a grid has.
List<(String, List<_Line>)> _linesOf(
  BuildContext context,
  List<Element> elements,
  Screen screen, {
  double width = 0,
}) {
  final groups = <(String, List<_Line>)>[];
  final hasOwnGrid = HyperScope.of(context).registry.hasOwnGrid;
  final parts = listParts(elements, hasOwnGrid: hasOwnGrid);
  final hasRows = elements.any((element) => holdsList(element, hasOwnGrid: hasOwnGrid));
  final plain = isPlain(elements);
  for (final part in parts) {
    final last = groups.lastOrNull?.$2.last;
    final followsRows = last is _Row || last is _Label || last is _Header;
    final lines = <_Line>[];
    switch (part) {
      case ContentPart(:final key, :final element):
        final isAtEnd = !hasRows && part == parts.last;
        lines.add(_Content(key, element, followsRows: followsRows, isAtEnd: isAtEnd));
      case CardsPart(:final grid, :final cards):
        final (:columns, lines: gridded) = gridLines(context, grid, cards, width);
        for (final (index, cards) in gridded.indexed) {
          lines.add(
            _Cards(
              // Its first card keeps a line in place when others are added below.
              cards.first.$1,
              cards,
              columns: columns,
              spacing: grid.spacing,
              followsRows: followsRows && index == 0,
              isLast: index == gridded.length - 1,
            ),
          );
        }
      case GroupPart(:final key, :final section, :final rows):
        final header = section?['header'];
        if (section != null && isCollapsible(section)) {
          lines.add(_Header('$key/header', section));
          // What is in a closed one still belongs to its form, which sends it.
          if (!screen.sections.isOpen(section)) {
            groups.add((key, lines));
            continue;
          }
        } else if (header != null || (followsRows && !plain)) {
          // Without a header, an empty one keeps the groups apart.
          lines.add(_Label('$key/header', header ?? '', isHeader: header != null));
        }
        for (final (index, (key, element)) in rows.indexed) {
          lines.add(
            _Row(key, element, isFirst: index == 0, isLast: index == rows.length - 1, isPlain: plain),
          );
        }
        if (section?['footer'] case final footer?) {
          lines.add(_Label('$key/footer', footer, isHeader: false));
        }
    }
    if (lines.isNotEmpty) groups.add((part.key, lines));
  }
  return groups;
}

/// What a screen holds, all in one scroll view. Rows are built when they come into view, and what is
/// beside them always is.
class ScreenList extends StatelessWidget {
  const ScreenList(this.elements, this.screen, {super.key, this.reachesTop = false});
  final List<Element> elements;
  final Screen screen;

  /// Whether the picture that it begins with goes to all the edges.
  final bool reachesTop;

  @override
  // Around every list, so that nothing is drawn anew when a grid comes or goes.
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) => _build(context, constraints.maxWidth));

  Widget _build(BuildContext context, double width) {
    final hasOwnGrid = HyperScope.of(context).registry.hasOwnGrid;
    final hasRows = elements.any((element) => holdsList(element, hasOwnGrid: hasOwnGrid));
    final wide =
        const EdgeInsets.symmetric(horizontal: 16) +
        MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0);
    final groups = _linesOf(context, elements, screen, width: width - wide.horizontal);
    final plain = isPlain(elements);
    final hasMargins = hasRows ? !plain : elements.any(fillsScreen);
    final isFilled = switch (groups.lastOrNull?.$2.last) {
      final _Content line => line.isAtEnd && fillsScreen(line.element),
      _ => false,
    };
    // An empty state has room of its own.
    final bottom = BottomSpace.of(context) - (isFilled ? 16 : 0);
    final margins = hasMargins ? wide : EdgeInsets.zero;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          key: const ValueKey('top'),
          padding: EdgeInsets.only(top: hasRows && !plain && !reachesTop ? 4 : 0),
        ),
        for (final (key, lines) in groups)
          SliverPadding(
            key: ValueKey(key),
            padding: reachesTop && key == groups.first.$1
                ? EdgeInsets.zero
                : lines.first is _Cards
                ? wide
                : margins,
            sliver: switch (lines.first) {
              final _Content line => _content(line, bottom),
              _ => _rows(lines),
            },
          ),
        SliverPadding(
          key: const ValueKey('bottom'),
          padding: EdgeInsets.only(bottom: bottom),
        ),
        for (final element in takenApart(elements, hasOwnGrid: hasOwnGrid))
          SliverToBoxAdapter(
            key: ValueKey(element.uid),
            child: withTriggers(element, screen, const SizedBox.shrink()),
          ),
      ],
    );
  }

  Widget _content(_Content line, double bottom) => SliverLayoutBuilder(
    builder: (context, constraints) {
      // An empty state takes the room that is left.
      final room = line.isAtEnd && fillsScreen(line.element)
          ? constraints.viewportMainAxisExtent - constraints.precedingScrollExtent - bottom
          : 0.0;
      return SliverToBoxAdapter(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: max(0, room)),
          child: _LineView(line, screen),
        ),
      );
    },
  );

  Widget _rows(List<_Line> lines) {
    final indexes = {for (final (index, line) in lines.indexed) line.key: index};
    return SliverList.builder(
      itemCount: lines.length,
      findChildIndexCallback: (key) => indexes[(key as ValueKey<String>).value],
      itemBuilder: (context, index) => _LineView(lines[index], screen, key: ValueKey(lines[index].key)),
    );
  }
}

/// A list where it can't scroll, such as in a column.
class MisplacedList extends StatelessWidget {
  const MisplacedList(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    warn(misplacedList);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (_, lines) in _linesOf(context, [node.element], node.screen))
          for (final line in lines) _LineView(line, node.screen, key: ValueKey(line.key)),
      ],
    );
  }
}

/// Sections are rounded groups with a small gap between rows.
class _LineView extends StatelessWidget {
  const _LineView(this.line, this.screen, {super.key});
  final _Line line;
  final Screen screen;

  @override
  Widget build(BuildContext context) => switch (line) {
    final _Content content => Padding(
      padding: EdgeInsets.only(top: content.followsRows ? 12 : 0, bottom: content.isAtEnd ? 0 : 12),
      child: RowScope(isRow: false, child: ElementView(content.element, screen)),
    ),
    final _Label label => _label(context, label),
    final _Header header => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SectionHeader(
        header.section,
        screen,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
    final _Row row => _row(context, row),
    final _Cards line => Padding(
      padding: EdgeInsets.only(top: line.followsRows ? 12 : 0, bottom: line.isLast ? 12 : line.spacing),
      child: GridLine(line.cards, screen, columns: line.columns, spacing: line.spacing),
    ),
  };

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
    Radius corner({required bool isOuter}) => Radius.circular(row.isPlain ? 0 : (isOuter ? 20 : 4));
    final top = corner(isOuter: row.isFirst);
    final bottom = corner(isOuter: row.isLast);
    final shape = BorderRadius.vertical(top: top, bottom: bottom);
    final line = Padding(
      padding: EdgeInsets.only(bottom: row.isLast || row.isPlain ? 0 : 2),
      child: ClipRRect(
        borderRadius: shape,
        child: _Swipeable(
          row.element,
          screen,
          child: Material(
            color: rowColor(context),
            borderRadius: shape,
            clipBehavior: Clip.antiAlias,
            child: RowScope(
              isRow: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: ElementView(row.element, screen),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        line,
        if (row.isPlain && !row.isLast)
          const PositionedDirectional(start: 16, end: 0, bottom: 0, child: Divider(height: 1)),
      ],
    );
  }
}

/// A full swipe runs an edge's first action. Screen readers offer them all.
class _Swipeable extends StatelessWidget {
  const _Swipeable(this.row, this.screen, {required this.child});
  final Element row;
  final Screen screen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final groups = row.children.where((child) => child.tag == 'swipe-actions');
    if (groups.isEmpty) return child;
    final scope = HyperScope.of(context);
    List<Node> actions({required bool leading}) => [
      for (final group in groups)
        if ((group['edge'] == 'leading') == leading)
          for (final action in drawn(group.children)) Node(action, screen, scope),
    ];
    final start = actions(leading: true);
    final end = actions(leading: false);
    return Semantics(
      customSemanticsActions: {
        for (final action in [...start, ...end])
          if (!action.isDisabled) CustomSemanticsAction(label: action.label): action.perform,
      },
      child: Dismissible(
        key: ValueKey(row.uid),
        direction: switch ((start.firstOrNull?.isDisabled ?? true, end.firstOrNull?.isDisabled ?? true)) {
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
