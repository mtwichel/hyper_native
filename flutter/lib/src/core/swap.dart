import 'element.dart';

enum SwapStyle { outer, inner, append, prepend, before, after, delete, none }

typedef Target = bool Function(Element);

/// Reads `#id`, or `this` for the element that carries it.
Target? parseTarget(String? text, {required Element on}) {
  if (text == 'this') return (element) => element.uid == on.uid;
  if (text != null && text.startsWith('#')) {
    final id = text.substring(1);
    return (element) => element.id == id;
  }
  return null;
}

extension Swapping on Element {
  /// This tree with content placed at the first match, or null if there was none.
  ///
  /// The root itself can be filled but not replaced or removed.
  Element? swap(Target target, SwapStyle style, List<Element> content) {
    if (target(this)) return _fill(style, content);
    for (final (index, child) in children.indexed) {
      final List<Element>? replacement;
      if (target(child)) {
        replacement = switch (style) {
          SwapStyle.outer => content,
          SwapStyle.before => [...content, child],
          SwapStyle.after => [child, ...content],
          SwapStyle.delete => const [],
          _ => [child._fill(style, content)!],
        };
      } else {
        final swapped = child.swap(target, style, content);
        replacement = swapped == null ? null : [swapped];
      }
      if (replacement != null) {
        return copyWith(children: [...children.take(index), ...replacement, ...children.skip(index + 1)]);
      }
    }
    return null;
  }

  Element? _fill(SwapStyle style, List<Element> content) => switch (style) {
    SwapStyle.inner => copyWith(children: content, text: ''),
    SwapStyle.append => copyWith(children: [...children, ...content]),
    SwapStyle.prepend => copyWith(children: [...content, ...children]),
    SwapStyle.none => this,
    _ => null,
  };

  /// Applies an `<update>` found in a response. Null if its target isn't here.
  Element? apply(Element update) {
    final target = parseTarget(update['target'], on: update);
    if (target == null) return null;
    final style = SwapStyle.values.asNameMap()[update['swap']];
    if (update.children.isEmpty && style == null) return _setAttributes(target, update);
    return swap(target, style ?? SwapStyle.outer, update.children);
  }

  Element? _setAttributes(Target target, Element update) {
    if (target(this)) return withAttributesOf(update);
    for (final (index, child) in children.indexed) {
      if (child._setAttributes(target, update) case final changed?) {
        return copyWith(children: [...children]..[index] = changed);
      }
    }
    return null;
  }

  /// An empty value removes the attribute.
  Element withAttributesOf(Element update) => copyWith(
    attributes: {...attributes, ...update.attributes}
      ..['target'] = attributes['target'] ?? ''
      ..removeWhere((_, value) => value.isEmpty),
  );
}
