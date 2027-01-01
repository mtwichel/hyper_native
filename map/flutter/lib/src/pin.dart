import 'package:hyper_native/hyper_native.dart';
import 'package:latlong2/latlong.dart';

/// A place that the server named.
typedef Pin = ({String key, Node node, String title, LatLng place, bool isSelected});

/// Those of a map, without the ones that have no place on it.
List<Pin> pinsOf(Node map) {
  final seen = <String>{};
  return [
    for (final (index, node) in map.nodes('pin').indexed)
      if ((node.number('latitude'), node.number('longitude')) case (final latitude?, final longitude?)
          when latitude.abs() <= 90 && longitude.abs() <= 180)
        (
          key: switch (node.element.id) {
            final id? when seen.add(id) => '#$id',
            _ => '$index',
          },
          node: node,
          title: node.string('title') ?? node.words.pin,
          place: LatLng(latitude, longitude),
          isSelected: node.boolean('selected'),
        ),
  ];
}
