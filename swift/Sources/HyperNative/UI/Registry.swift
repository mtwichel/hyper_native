#if os(iOS)
  import SwiftUI

  /// The native views the server can name.
  @MainActor
  public struct Registry {
    struct Component {
      let handlesTaps: Bool
      let view: @MainActor (Node) -> AnyView
    }

    private(set) var catalogs: [String] = ["core/1"]
    private(set) var components: [String: Component] = [:]
    private(set) var inputs: [String: @Sendable (Element) -> String] = ["search": { _ in "" }]
    private(set) var icons: [String: String] = coreIcons
    /// From `HyperView`, so that whatever draws has it.
    var theme = Theme()

    /// Starts with the core catalog. `catalog` names yours, such as `coffee/1`, so the
    /// server can tell which components this version of the app has.
    public init(catalog: String? = nil) {
      registerCore()
      if let catalog { catalogs.append(catalog) }
    }

    /// Draws a tag with a view of yours.
    ///
    /// If the server gives the element something to do, the whole view becomes a button.
    /// Pass `handlesTaps` to call `node.perform()` yourself instead.
    public mutating func component<V: View>(
      _ tag: String, handlesTaps: Bool = false, @ViewBuilder view: @escaping @MainActor (Node) -> V
    ) {
      components[tag] = Component(handlesTaps: handlesTaps) { AnyView(view($0)) }
    }

    /// Draws a tag that has a value, sent with the form it is in. Use `node.value`.
    public mutating func input<V: View>(
      _ tag: String, default value: @escaping @Sendable (Element) -> String = { _ in "" },
      @ViewBuilder view: @escaping @MainActor (Node) -> V
    ) {
      inputs[tag] = value
      component(tag, handlesTaps: true, view: view)
    }

    /// Maps an icon name to an SF Symbol.
    public mutating func icon(_ name: String, systemName: String) {
      icons[name] = systemName
    }

    private static let coreIcons = [
      "add": "plus", "back": "chevron.backward", "bag": "bag", "card": "creditcard", "check": "checkmark",
      "close": "xmark", "edit": "pencil", "filter": "line.3.horizontal.decrease", "heart": "heart",
      "heart-filled": "heart.fill", "home": "house", "info": "info.circle", "more": "ellipsis",
      "person": "person", "question": "questionmark.circle", "receipt": "receipt",
      "search": "magnifyingglass", "settings": "gearshape", "share": "square.and.arrow.up", "trash": "trash",
    ]
  }

  /// What a component gets: its element, and the one thing it can do.
  @MainActor
  public struct Node {
    public let element: Element
    let screen: Screen
    let app: HyperApp
    let registry: Registry
    var theme: Theme { registry.theme }

    public func string(_ name: String) -> String? { element[name] }
    public func int(_ name: String) -> Int? { element[name].flatMap { Int($0) } }
    public func double(_ name: String) -> Double? { element[name].flatMap { Double($0) } }
    public func bool(_ name: String) -> Bool { element[name] == "true" }
    public var text: String { element.text }

    /// Whether this element's request is running.
    public var isBusy: Bool { screen.busy.contains(element.uid) }

    /// Runs what the server gave this element to do.
    public func perform() {
      Task { await app.tap(element, on: screen) }
    }

    /// The native views for the elements inside this one.
    public var children: some View {
      Elements(elements: element.children, screen: screen)
    }

    /// An input's value, as the server will get it.
    public var value: Binding<String> { value(delay: .zero) }

    func value(delay: Duration) -> Binding<String> {
      Binding {
        app.value(of: element, on: screen)
      } set: {
        app.enter($0, into: element, on: screen, delay: delay)
      }
    }

    func symbol(_ attribute: String) -> String? {
      element[attribute].map { registry.icons[$0] ?? "questionmark.square.dashed" }
    }
  }
#endif
