import 'package:material_ui/material_ui.dart' hide Element;

import '../core/slot.dart';
import 'image_view.dart';
import 'list_view.dart';
import 'registry.dart';

double _size(Node node) => switch (node.string('size')) {
  'small' => 28,
  'large' => 72,
  _ => 40,
};

class AvatarView extends StatelessWidget {
  const AvatarView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final name = node.string('name') ?? '';
    return Semantics(
      label: name,
      image: name.isNotEmpty,
      excludeSemantics: true,
      child: _Avatar(node, _size(node)),
    );
  }
}

/// People who overlap, and how many more there are. It is one thing to a screen reader, with all the names.
class AvatarStackView extends StatelessWidget {
  const AvatarStackView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final people = [
      for (final child in drawn(node.element.children))
        if (child.tag == 'avatar') node.at(child),
    ];
    final max = node.integer('max') ?? 5;
    final shown = people.take(max < 1 ? 1 : max).toList();
    final more = people.length - shown.length;
    final size = _size(node);
    final circles = [
      for (final person in shown) _Avatar(person, size),
      if (more > 0) _Circle(size, child: _Letters('+$more', size)),
    ];
    return Semantics(
      label: [for (final person in people) ?person.string('name')].join(', '),
      image: true,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, circle) in circles.indexed)
            Align(
              alignment: AlignmentDirectional.centerStart,
              // The next one covers the rest.
              widthFactor: index < circles.length - 1 ? (size * 0.75 + 4) / (size + 4) : 1,
              heightFactor: 1,
              // Sets each one apart from the one under it.
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: rowColor(context), shape: BoxShape.circle),
                child: circle,
              ),
            ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.node, this.size);
  final Node node;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letters = initials(node.string('name') ?? '');
    final standIn = node.image('fallback-asset');
    final icon = node.icon('fallback-icon');
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: Picture(
          pictureOf(node),
          placeholder: (context, {required hasFailed}) => hasFailed && standIn != null
              ? Image(image: standIn, fit: BoxFit.cover, excludeFromSemantics: true)
              : _Circle(
                  size,
                  child: hasFailed && icon != null || letters.isEmpty
                      ? Icon((hasFailed ? icon : null) ?? Icons.person, size: size * 0.6, color: color)
                      : _Letters(letters, size),
                ),
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle(this.size, {required this.child});
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Color.alphaBlend(
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
        rowColor(context),
      ),
      shape: BoxShape.circle,
    ),
    child: child,
  );
}

/// As large as the picture would be, whatever the user's text size.
class _Letters extends StatelessWidget {
  const _Letters(this.text, this.size);
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    textScaler: TextScaler.noScaling,
    style: TextStyle(
      fontSize: size * 0.38,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.primary,
    ),
  );
}

/// The first letters of the first and the last word, such as `AL` for "Ada King Lovelace".
String initials(String name) {
  final words = [
    for (final word in name.split(RegExp(r'\s+')))
      if (word.isNotEmpty) word,
  ];
  return [
    for (final word in words.length > 1 ? [words.first, words.last] : words)
      word.characters.first.toUpperCase(),
  ].join();
}
