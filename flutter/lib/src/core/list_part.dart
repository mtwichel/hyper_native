import 'element.dart';
import 'grid.dart';
import 'slot.dart';

/// A piece of a screen, all of which scrolls as one. Each element beside a list is one by itself, whether
/// there is a list or not, so that a swap which adds or removes one leaves the others alone.
sealed class ListPart {
  const ListPart(this.key);
  final String key;
}

/// An element beside a list, which is not a row.
class ContentPart extends ListPart {
  const ContentPart(super.key, this.element);
  final Element element;
}

/// Rows that belong together. Those outside a [section] form groups of their own.
class GroupPart extends ListPart {
  const GroupPart(super.key, this.section, this.rows);
  final Element? section;
  final List<(String, Element)> rows;
}

/// The cards of a [grid], which are not rows either.
class CardsPart extends ListPart {
  const CardsPart(super.key, this.grid, this.cards);
  final Grid grid;
  final List<(String, Element)> cards;
}

/// Whether it is a list or grid that scrolls with the screen, or a form or slot around one. An app with a
/// `grid` of its own ([hasOwnGrid]) draws that as any other component.
bool holdsList(Element element, {bool hasOwnGrid = false}) =>
    element.tag == 'list' ||
    (element.tag == 'grid' && !hasOwnGrid) ||
    ((element.tag == 'form' || element.tag == 'slot') &&
        element.children.any((child) => holdsList(child, hasOwnGrid: hasOwnGrid)));

/// Whether the rows go from edge to edge. A screen draws all its lists alike, so every one has to say so.
bool isPlain(List<Element> elements) {
  final lists = takenApart(elements).where((element) => element.tag == 'list');
  return lists.isNotEmpty && lists.every((list) => list['style'] == 'plain');
}

/// A screen without its bar, where a pushed one has nothing to go back with but the system.
bool hidesBar(Element? content) => content?['bar'] == 'hidden';

/// Whether what a screen begins with is a picture that goes up to the top of the display. A search has its
/// place in the bar, which then stays as it is.
bool reachesTop(Element? content) {
  if (content == null) return false;
  final hasSearch = content.children.any((child) => child.tag == 'search');
  if (!hidesBar(content) && (content['bar'] != 'overlay' || hasSearch)) return false;
  return switch (listParts(content.children).firstOrNull) {
    ContentPart(:final element) => element.tag == 'image',
    _ => false,
  };
}

const misplacedList =
    'A <list> or <grid> scrolls with its screen, and draws only the rows in view, if it is a child of the '
    '<screen>, or of a <form> or <slot> that is. This one is somewhere else, so all of it is drawn at once.';

List<ListPart> listParts(List<Element> elements, {bool hasOwnGrid = false}) {
  final parts = <ListPart>[];

  void addRows(String prefix, Element list) {
    List<(String, Element)>? loose;
    var looseCount = 0;
    for (final (key, element) in keyed(list.children)) {
      if (isEmptySection(element)) continue;
      if (element.tag == 'section') {
        loose = null;
        parts.add(
          GroupPart('$prefix$key', element, [
            for (final (row, child) in keyed(element.children)) ('$prefix$key/$row', child),
          ]),
        );
        continue;
      }
      if (loose == null) parts.add(GroupPart('${prefix}loose/${++looseCount}', null, loose = []));
      loose.add(('$prefix$key', element));
    }
  }

  void collect(String prefix, List<Element> elements) {
    for (final (key, element) in keyed(elements)) {
      if (element.tag == 'list') {
        addRows('$prefix$key/', element);
      } else if (element.tag == 'grid' && !hasOwnGrid) {
        parts.add(
          CardsPart('$prefix$key', Grid(element), [
            for (final (card, child) in keyed(element.children)) ('$prefix$key/$card', child),
          ]),
        );
      } else if (element.tag == 'form') {
        collect('$prefix$key/', element.children);
      } else {
        parts.add(ContentPart('$prefix$key', element));
      }
    }
  }

  collect('', elements);
  return parts;
}

/// The lists and forms that [listParts] takes apart, which may still have a trigger.
List<Element> takenApart(List<Element> elements, {bool hasOwnGrid = false}) => [
  for (final element in drawn(elements))
    if (element.tag == 'list' || element.tag == 'form' || (element.tag == 'grid' && !hasOwnGrid)) ...[
      element,
      if (element.tag == 'form') ...takenApart(element.children, hasOwnGrid: hasOwnGrid),
    ],
];
