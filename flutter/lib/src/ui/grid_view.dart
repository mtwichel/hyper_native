import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/element.dart';
import '../core/grid.dart';
import '../core/list_part.dart';
import '../core/navigation.dart';
import '../core/slot.dart';
import 'element_view.dart';
import 'registry.dart';
import 'warning.dart';

typedef Cards = List<(String, Element)>;

/// The cards of each line of a grid that is [width] wide.
({int columns, List<Cards> lines}) gridLines(BuildContext context, Grid grid, Cards cards, double width) {
  final columns = grid.columns(width, textScale: MediaQuery.textScalerOf(context).scale(16) / 16);
  return (
    columns: columns,
    lines: [for (var i = 0; i < cards.length; i += columns) cards.sublist(i, min(i + columns, cards.length))],
  );
}

/// One line of a grid. The last one may be shorter, and its cards are as wide as the others.
class GridLine extends StatelessWidget {
  const GridLine(this.cards, this.screen, {super.key, required this.columns, required this.spacing});
  final Cards cards;
  final Screen screen;
  final int columns;
  final double spacing;

  @override
  Widget build(BuildContext context) => RowScope(
    isRow: false,
    child: TextAlignScope(
      TextAlign.start,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: spacing,
        children: [
          for (final (key, card) in cards) Expanded(key: ValueKey(key), child: ElementView(card, screen)),
          for (var i = cards.length; i < columns; i++) const Spacer(),
        ],
      ),
    ),
  );
}

/// A grid where it can't scroll, such as in a column.
class MisplacedGrid extends StatelessWidget {
  const MisplacedGrid(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    warn(misplacedList);
    final grid = Grid(node.element);
    return LayoutBuilder(
      builder: (context, constraints) {
        final (:columns, :lines) = gridLines(
          context,
          grid,
          keyed(node.element.children),
          constraints.maxWidth,
        );
        return Column(
          spacing: grid.spacing,
          children: [
            for (final cards in lines)
              GridLine(
                cards,
                node.screen,
                key: ValueKey(cards.first.$1),
                columns: columns,
                spacing: grid.spacing,
              ),
          ],
        );
      },
    );
  }
}
