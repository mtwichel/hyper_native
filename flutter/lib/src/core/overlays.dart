import 'element.dart';
import 'slot.dart';

/// The corners of an `image` that a badge can be in.
const corners = ['top-leading', 'top-trailing', 'bottom-leading', 'bottom-trailing'];

Iterable<Element> _badges(Element image) => drawn(image.children).where((child) => child.tag == 'badge');

List<Element> badgesIn(String corner, Element image) => [
  for (final badge in _badges(image))
    if ((corners.contains(badge['corner']) ? badge['corner'] : corners.last) == corner) badge,
];

/// The one along the lower edge of an `image`, which a circle does not have.
Element? progressBarOf(Element image) => image['shape'] == 'circle'
    ? null
    : drawn(image.children)
          .where((child) => child.tag == 'progress' && progressValueOf(child) != null)
          .firstOrNull;

/// From 0 to 1.
double? progressValueOf(Element progress) {
  final value = double.tryParse(progress['value'] ?? '');
  return value != null && value.isFinite ? value.clamp(0, 1) : null;
}

/// What a screen reader says of an `image`, with all that is on it.
String? pictureLabelOf(Element image) {
  final parts = [
    ?image['label'],
    for (final badge in _badges(image)) badge.text,
    if (progressBarOf(image) case final bar?) '${(progressValueOf(bar)! * 100).round()}%',
  ].where((part) => part.isNotEmpty);
  return parts.isEmpty ? null : parts.join(', ');
}
