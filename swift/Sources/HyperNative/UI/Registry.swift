#if os(iOS) || os(macOS)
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
    private(set) var inputs: [String: @Sendable (Element) -> String] = ["search": { _ in "" }, "hidden": { _ in "" }]
    private(set) var icons: [String: String] = coreIcons
    private(set) var images: [String: Image] = [:]
    /// Whether the app has a `grid` of its own, which is then no list.
    private(set) var hasOwnGrid = false
    private(set) var sounds: [String: URL] = [:]
    /// From `HyperView`, so that whatever draws has them.
    var theme = Theme()
    var words = Words()

    /// Starts with the core catalog. `catalog` names yours, such as `coffee/1`, so the
    /// server can tell which components this version of the app has.
    public init(catalog: String? = nil) {
      registerCore()
      hasOwnGrid = false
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
      if tag == "grid" { hasOwnGrid = true }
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

    /// Names a picture that is built into the app, such as `Image(.logo)` from its asset catalog.
    public mutating func image(_ name: String, _ image: Image) {
      images[name] = image
    }

    /// A sound the server can name, in a file of your app: WAV, AIFF or CAF, of at most 30 seconds.
    public mutating func sound(_ name: String, _ file: URL) {
      sounds[name] = file
    }
  }

  /// What a component gets: its element, and the one thing it can do.
  @MainActor
  public struct Node {
    public let element: Element
    let screen: Screen
    let app: HyperApp
    let registry: Registry
    /// Whether it is a row of a list itself, rather than inside one.
    public var isRow = false
    var theme: Theme { registry.theme }
    /// What the client itself says, in the words that the app gave `HyperView`.
    public var words: Words { registry.words }

    public func string(_ name: String) -> String? { element[name] }
    public func int(_ name: String) -> Int? { element[name].flatMap { Int($0) } }
    public func double(_ name: String) -> Double? { element[name].flatMap { Double($0) } }
    public func bool(_ name: String) -> Bool { element[name] == "true" }
    public var text: String { element.text }

    /// Resolves an address against the screen's own. Nil unless it is `http` or `https`.
    public func url(_ name: String) -> URL? {
      guard let text = element[name], let url = URL(string: text, relativeTo: screen.url)?.absoluteURL,
        ["http", "https"].contains(url.scheme?.lowercased())
      else { return nil }
      return url
    }

    /// The icon that an attribute names, or a question mark if this version of the app lacks it.
    public func icon(_ name: String) -> Image? { element[name].map(iconNamed) }

    /// The same for a name of your own.
    public func iconNamed(_ name: String) -> Image {
      Image(systemName: registry.icons[name] ?? "questionmark.square.dashed")
    }

    /// The built-in picture that an attribute names, or nil if this version of the app lacks it.
    public func image(_ name: String) -> Image? {
      guard let asset = element[name] else { return nil }
      if registry.images[asset] == nil { warn("No picture is registered as \"\(asset)\", for the \(name) of <\(element.tag)>.") }
      return registry.images[asset]
    }

    /// Whether this element's request is running.
    public var isBusy: Bool { screen.busy.contains(element.uid) }

    /// Whether the server has turned this element off. It then looks so, and does nothing, without any code.
    public var isDisabled: Bool { element.isDisabled }

    /// Whether this element is chosen, also if only the user has said so and the server has yet to answer.
    public var isSelected: Bool { screen.guesses.isSelected(element) }

    /// Runs what the server gave this element to do.
    public func perform() {
      Task { await app.tap(element, on: screen) }
    }

    /// Whether a tap on it does something.
    public var isTappable: Bool { element.isTappable }

    /// The elements with a tag inside this one, also in a `slot`, for a component that draws them itself, such
    /// as the pins of a map. Each can do what the server gave it.
    public func nodes(_ tag: String) -> [Node] {
      element.children.drawn.filter { $0.tag == tag }
        .map { Node(element: $0, screen: screen, app: app, registry: registry) }
    }

    /// The native views for the elements inside this one.
    public var children: some View {
      Elements(elements: element.children, screen: screen).environment(\.isRow, false)
    }

    /// An input's value, as the server will get it.
    public var value: Binding<String> { value(delay: .zero) }

    func choose(_ option: Option) { app.choose(option, for: element, on: screen) }

    /// The file the user chose, in a component that takes the place of `file-field`. Its `value` is the name.
    public var file: PickedFile? { screen.files[element.uid] }

    /// Chooses the file at a `file:` URL, of which the app makes a copy, unless it is larger than `max-size`.
    /// An image is made to fit `max-pixels` first.
    public func pickFile(at url: URL) throws { pick(try PickedFile(copying: url)) }

    /// Nil takes the file away again.
    @discardableResult
    func pick(_ file: PickedFile?) -> Task<Bool, Never>? { app.pick(file, for: element, on: screen) }

    /// How much of the file has been sent, from 0 to 1. Nil while it is not being sent.
    public var progress: Double? { screen.progress[element.uid] }

    /// How long `text-field` waits for the next key.
    nonisolated public static let typingDelay = Duration.milliseconds(300)

    /// The same, but waits `delay` for another change before it saves itself.
    public func value(delay: Duration) -> Binding<String> {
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
