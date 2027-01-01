#if os(iOS) || os(macOS)
  import HyperNative
  import MapKit

  /// A place that the server named.
  @MainActor
  struct Pin: @MainActor Identifiable {
    let id: String
    let node: Node
    let title: String
    let place: CLLocationCoordinate2D
    var isSelected: Bool { node.bool("selected") }

    /// Those of a map, without the ones that have no place on earth.
    static func all(in map: Node) -> [Pin] {
      var seen: Set<String> = []
      return map.nodes("pin").enumerated().compactMap { index, node in
        guard let latitude = node.double("latitude"), let longitude = node.double("longitude"),
          abs(latitude) <= 90, abs(longitude) <= 180
        else { return nil }
        let id = node.element.id.flatMap { seen.insert($0).inserted ? "#\($0)" : nil } ?? "\(index)"
        return Pin(
          id: id, node: node, title: node.string("title") ?? node.words.pin,
          place: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
      }
    }
  }

  /// What a map has to show for all of these to be on it, with room for the pins. At least a kilometer.
  func area(around places: [CLLocationCoordinate2D]) -> MKMapRect? {
    guard let first = places.first else { return nil }
    let area = places.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: MKMapSize())) }
    let least = MKMapPointsPerMeterAtLatitude(first.latitude) * 1000
    let width = max(area.width * 1.6, least)
    let height = max(area.height * 1.6, least)
    return MKMapRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
  }
#endif
