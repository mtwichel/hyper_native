import 'element.dart';

/// Tags that are part of their parent rather than something to draw.
const parts = {'fallback', 'option', 'swipe-actions', 'toolbar', 'search', 'hidden'};

/// What to draw, in order, with a key that keeps each one's state across swaps. A slot gives way to
/// what is in it, without changing the keys of what comes after.
List<(String, Element)> keyed(List<Element> elements) {
  final seen = <String>{};
  Iterable<(String, Element)> open(String prefix, List<Element> elements) sync* {
    for (final (index, element) in elements.indexed) {
      if (parts.contains(element.tag)) continue;
      final id = element.id;
      final key = id != null && seen.add(id) ? '#$id' : '$prefix${element.tag}/$index';
      if (element.tag == 'slot') {
        yield* open('$key/', element.children);
      } else {
        yield (key, element);
      }
    }
  }

  return open('', elements).toList();
}

List<Element> drawn(List<Element> elements) => [for (final (_, element) in keyed(elements)) element];

/// A section with nothing to show takes no space.
bool isEmptySection(Element element) =>
    element.tag == 'section' &&
    element['header'] == null &&
    element['footer'] == null &&
    keyed(element.children).isEmpty;
