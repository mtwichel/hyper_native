import 'dart:math';

import 'element.dart';

/// How a `<grid>` shares its width.
class Grid {
  Grid(Element element)
    : spacing = max(0, double.tryParse(element['spacing'] ?? '') ?? 12),
      _leastWidth = max(1, double.tryParse(element['min-item-width'] ?? '') ?? 160);

  final double spacing;
  final double _leastWidth;

  /// As many as fit. Larger text needs wider cards, and so fewer of them.
  int columns(double width, {required double textScale}) =>
      ((width + spacing) / (_leastWidth * textScale + spacing)).clamp(1, 100).toInt();
}
