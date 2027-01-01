#if os(iOS) || os(macOS)
  import HyperNative
  import MapKit
  import SwiftUI

  extension Registry {
    /// Draws `<map>` and the `<pin>`s in it with Apple's MapKit, which needs no key.
    public mutating func addMap() {
      component("map", handlesTaps: true) { node in
        MapView(pins: Pin.all(in: node), label: node.string("label") ?? node.words.map, ratio: node.double("ratio"))
      }
    }
  }

  struct MapView: View {
    let pins: [Pin]
    let label: String
    let ratio: Double?
    @State private var camera: MapCameraPosition
    @State private var hasFitted: Bool

    init(pins: [Pin], label: String, ratio: Double?) {
      self.pins = pins
      self.label = label
      self.ratio = ratio
      // Only what the first of these has counts. After that, the camera is the user's.
      let area = area(around: pins.map(\.place))
      _camera = State(initialValue: area.map { .rect($0) } ?? .automatic)
      _hasFitted = State(initialValue: area != nil)
    }

    var body: some View {
      Map(position: $camera) {
        ForEach(pins) { pin in
          Annotation(pin.title, coordinate: pin.place, anchor: .bottom) { PinView(pin: pin) }
        }
      }
      .aspectRatio(ratio.flatMap { $0 > 0 ? $0 : nil } ?? 1.5, contentMode: .fit)
      .clipShape(.rect(cornerRadius: 12))
      .accessibilityElement(children: .contain)
      .accessibilityLabel(label)
      .onChange(of: pins.map(\.id)) {
        guard !hasFitted, let area = area(around: pins.map(\.place)) else { return }
        camera = .rect(area)
        hasFitted = true
      }
    }
  }

  private struct PinView: View {
    let pin: Pin

    var body: some View {
      if pin.node.isTappable {
        Button(action: pin.node.perform) { picture.contentShape(.rect) }.buttonStyle(.plain)
          .accessibilityLabel(pin.title)
          .accessibilityAddTraits(pin.isSelected ? .isSelected : [])
      } else {
        picture
          .accessibilityElement()
          .accessibilityLabel(pin.title)
          .accessibilityAddTraits(pin.isSelected ? [.isImage, .isSelected] : .isImage)
      }
    }

    private var picture: some View {
      Image(systemName: "mappin.circle.fill")
        .font(.system(size: pin.isSelected ? 40 : 28))
        .foregroundStyle(.white, .tint)
        .shadow(radius: 1)
        .frame(width: 44, height: 44, alignment: .bottom)
    }
  }
#endif
