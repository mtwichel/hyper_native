#if os(iOS) || os(macOS)
  import SwiftUI

  /// Where a main action is while the content scrolls under it.
  enum MainActionPlace {
    case floating, pinned
  }

  extension EnvironmentValues {
    @Entry var mainActionPlace: MainActionPlace?
  }

  /// The buttons that stay above the tab bar, and above the keyboard.
  struct MainActions: View {
    let floating: [Element]
    let pinned: [Element]
    let screen: Screen
    @Environment(\.registry) private var registry

    var body: some View {
      VStack(spacing: 0) {
        if !floating.isEmpty {
          VStack(alignment: .trailing, spacing: 12) { Elements(elements: floating, screen: screen) }
            .environment(\.mainActionPlace, .floating)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(16)
        }
        if !pinned.isEmpty {
          VStack(spacing: 8) { Elements(elements: pinned, screen: screen) }
            .environment(\.mainActionPlace, .pinned)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(registry?.theme.background.map(AnyShapeStyle.init) ?? AnyShapeStyle(.bar))
            .overlay(alignment: .top) { Divider() }
        }
      }
    }
  }

  struct MainActionLabel: View {
    let node: Node
    let place: MainActionPlace

    var body: some View {
      HStack(spacing: 8) {
        if let symbol = node.symbol("icon") { Image(systemName: symbol).accessibilityHidden(true) }
        Text(node.string("label") ?? "")
        if let badge = node.string("badge") {
          Text(badge).font(.footnote.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2)
            .background(.tertiary, in: .capsule)
        }
      }
      .frame(maxWidth: place == .pinned ? .infinity : nil)
    }
  }

  extension View {
    @ViewBuilder func mainActionStyle(isSecondary: Bool, place: MainActionPlace) -> some View {
      let sized = controlSize(.large).buttonBorderShape(place == .floating ? .capsule : .automatic)
      if !isSecondary {
        sized.buttonStyle(.borderedProminent).floats(place == .floating)
      } else {
        sized.buttonStyle(.bordered).floats(place == .floating)
      }
    }

    /// A bordered or disabled button would let the content show through.
    @ViewBuilder private func floats(_ floats: Bool) -> some View {
      if floats {
        background(.regularMaterial, in: .capsule).shadow(color: .black.opacity(0.2), radius: 8, y: 3)
      } else {
        self
      }
    }
  }
#endif
