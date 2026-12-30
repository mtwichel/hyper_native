#if os(iOS)
  import SwiftUI

  /// Draws elements in order. Ids keep a view's identity, and so its animations, across swaps.
  struct Elements: View {
    let elements: [Element]
    let screen: Screen

    var body: some View {
      ForEach(elements.keyed, id: \.key) { ElementView(element: $0.element, screen: screen) }
    }
  }

  extension [Element] {
    var keyed: [(key: String, element: Element)] {
      var seen: Set<String> = []
      return enumerated().filter { !$0.element.isPart }.map { index, element in
        let position = "\(element.tag)/\(index)"
        guard let id = element.id, seen.insert(id).inserted else { return (position, element) }
        return ("#\(id)", element)
      }
    }
  }

  struct ElementView: View {
    let element: Element
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.registry) private var registry
    @Environment(\.isRow) private var isRow

    var body: some View {
      if let registry {
        if let component = registry.components[element.tag] {
          let node = Node(element: element, screen: screen, app: app, registry: registry, isRow: isRow)
          tappable(component, node)
            .modifier(Triggers(element: element, screen: screen))
        } else if let fallback = element.children.first(where: { $0.tag == "fallback" }) {
          Elements(elements: fallback.children, screen: screen)
        } else {
          #if DEBUG
            Label("Unknown component <\(element.tag)>", systemImage: "exclamationmark.triangle")
              .font(.caption.monospaced())
              .foregroundStyle(.orange)
          #endif
        }
      }
    }

    @ViewBuilder private func tappable(_ component: Registry.Component, _ node: Node) -> some View {
      if element.isTappable || component.handlesTaps {
        control(component, node)
          .modifier(OwnTaps(isDisabled: node.isBusy || node.bool("disabled")))
      } else {
        component.view(node)
      }
    }

    @ViewBuilder private func control(_ component: Registry.Component, _ node: Node) -> some View {
      let handlesTaps = { registry?.components[$0]?.handlesTaps }
      if element.isTappable, !component.handlesTaps, element.holdsControl(handlesTaps) {
        TapArea(name: element.spokenName(handlesTaps), isBusy: node.isBusy, action: node.perform) {
          component.view(node)
        }
      } else if element.isTappable, !component.handlesTaps {
        Button(action: node.perform) {
          component.view(node).contentShape(.rect)
        }
        .buttonStyle(.plain)
      } else {
        component.view(node)
      }
    }
  }

  private struct Triggers: ViewModifier {
    let element: Element
    let screen: Screen
    @Environment(HyperApp.self) private var app

    func body(content: Content) -> some View {
      switch element.trigger {
      case .appear:
        // Not tied to the view, which the response usually replaces.
        content.onAppear { Task { await app.appear(element, on: screen) } }
      case .every(let seconds):
        content.task(id: element.uid) {
          while true {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            await Task { await app.poll(element, on: screen) }.value
          }
        }
      default:
        content
      }
    }
  }
#endif
