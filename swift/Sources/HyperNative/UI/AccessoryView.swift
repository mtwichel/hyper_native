#if os(iOS) || os(macOS)
  import SwiftUI

  /// Where the app's accessory is. The visible screen says where it ends, and leaves that much room.
  ///
  /// A tab view draws each tab apart, so an accessory in there would not keep its state from one to another.
  @MainActor @Observable
  final class AccessoryPlace {
    /// The part of the window that the screen has, without any bars.
    var frame: CGRect?
    var height: CGFloat = 0
  }

  extension EnvironmentValues {
    /// Nil in sheets and covers, which have no accessory.
    @Entry var accessoryPlace: AccessoryPlace?
  }

  /// What stays while the user moves around, over the screens at the place they left for it.
  struct AccessoryOverlay: ViewModifier {
    let app: HyperApp
    @State private var place = AccessoryPlace()

    func body(content: Content) -> some View {
      content
        .environment(\.accessoryPlace, place)
        .overlay {
          if let screen = app.accessory, let elements = screen.content?.children, !elements.drawn.isEmpty {
            GeometryReader { window in
              let all = window.frame(in: .global)
              let frame = place.frame ?? all
              // Down to the edge of the window, unless the tabs are there.
              let below = frame.maxY < all.maxY - 1 ? 0 : window.safeAreaInsets.bottom
              VStack(alignment: .leading, spacing: 0) { Elements(elements: elements, screen: screen) }
                .bodyFont(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { place.height = $0 }
                .background { Rectangle().fill(.bar).padding(.bottom, -below) }
                .overlay(alignment: .top) { Divider() }
                .frame(width: frame.width, height: max(0, frame.maxY - all.minY), alignment: .bottom)
                .offset(x: frame.minX - all.minX)
            }
            .id(ObjectIdentifier(screen))
            .onDisappear { place.height = 0 }
          }
        }
    }
  }

  /// Leaves room for the accessory under a screen.
  struct AccessoryRoom: ViewModifier {
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.accessoryPlace) private var place
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
      content
        .safeAreaPadding(.bottom, place?.height ?? 0)
        .background {
          Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        }
        .onChange(of: screen === app.baseScreen ? frame : nil, initial: true) {
          if let frame, screen === app.baseScreen { place?.frame = frame }
        }
    }
  }
#endif
