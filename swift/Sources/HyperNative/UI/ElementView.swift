#if os(iOS) || os(macOS)
  import SwiftUI

  /// Draws elements in order. Ids keep a view's identity, and so its animations, across swaps.
  struct Elements: View {
    let elements: [Element]
    let screen: Screen

    var body: some View {
      ForEach(elements.keyed, id: \.key) { ElementView(element: $0.element, screen: screen) }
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
          .modifier(OwnTaps(isDisabled: node.isBusy || node.isDisabled))
      } else {
        component.view(node)
      }
    }

    @ViewBuilder private func control(_ component: Registry.Component, _ node: Node) -> some View {
      let handlesTaps = { registry?.components[$0]?.handlesTaps }
      if element.isTappable, !component.handlesTaps, element.holdsControl(handlesTaps) {
        TapArea(
          name: element.spokenName(handlesTaps), isBusy: node.isBusy, isDisabled: node.isDisabled,
          traits: node.selectedTrait, action: node.perform
        ) {
          component.view(node)
        }
      } else if element.isTappable, !component.handlesTaps {
        Button(action: node.perform) {
          component.view(node).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(node.selectedTrait)
        .disabled(node.isDisabled)
      } else {
        // The system dims its buttons, but not the text of its fields.
        component.view(node)
          .opacity(node.isDisabled && registry?.inputs[element.tag] != nil ? 0.5 : 1)
          .disabled(node.isDisabled)
      }
    }
  }

  extension EnvironmentValues {
    /// The `uid`s of elements that ask the server also while they are scrolled away.
    @Entry var polledByScreen: Set<Int> = []
  }

  struct Triggers: ViewModifier {
    let element: Element
    let screen: Screen
    @Environment(HyperApp.self) private var app
    @Environment(\.polledByScreen) private var polledByScreen

    func body(content: Content) -> some View {
      switch element.trigger {
      case .every where polledByScreen.contains(element.uid):
        content
      case .appear:
        // Not tied to the view, which the response usually replaces.
        content.onAppear { Task { await app.appear(element, on: screen) } }
          .onChange(of: element.isDisabled) { Task { await app.appear(element, on: screen) } }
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
