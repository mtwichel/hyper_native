#if os(iOS) || os(macOS)
  import SwiftUI

  extension EnvironmentValues {
    /// Whether there is only room for a component's own size, as in an `item`.
    @Entry var isCompact = false
  }

  /// What is in an item's `<leading>` or `<trailing>`.
  struct ItemEdge: View {
    let elements: [Element]
    let node: Node

    var body: some View {
      HStack(spacing: 8) {
        ForEach(elements.keyed, id: \.key) { child in
          let view = ElementView(element: child.element, screen: node.screen)
          switch child.element.tag {
          case "image": view.frame(width: 40)
          case "progress" where child.element["value"] != nil: view.frame(width: 80)
          case "text-field": view.frame(maxWidth: 160)
          case "stepper":
            // Its label holds the value too.
            Text(node.app.value(of: child.element, on: node.screen)).monospacedDigit().accessibilityHidden(true)
            withError(view, child.element)
          case "toggle":
            withError(view, child.element)
          default: view
          }
        }
      }
      // The row says what they are for. VoiceOver still reads them.
      .labelsHidden()
      .environment(\.isCompact, true)
      .environment(\.isRow, false)
    }

    /// For those that have their error in their label, which doesn't show here.
    private func withError(_ view: some View, _ element: Element) -> some View {
      VStack(alignment: .trailing, spacing: 4) {
        view
        ErrorText(node: Node(element: element, screen: node.screen, app: node.app, registry: node.registry))
          .accessibilityHidden(true)
      }
    }
  }

  extension Node {
    var holdsControl: Bool { element.holdsControl { registry.components[$0]?.handlesTaps } }
  }
#endif
