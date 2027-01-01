#if os(iOS) || os(macOS)
  import SwiftUI

  /// Draws a piece of markup with your components, without a server. For Xcode previews and tests.
  ///
  /// The markup is one or more elements, or a whole `<screen>`, which a `list` needs. Its controls work, but nothing is
  /// sent, no screen opens, and a `confirm` counts as agreed to. `sent` has what would have been sent.
  public struct HyperPreview: View {
    /// There is no such element in the markup.
    public struct NotFound: Error, CustomStringConvertible {
      public let description: String
    }

    @MainActor private final class Model {
      let markup: String
      let app: HyperApp
      let error: String?

      init(_ markup: String, _ registry: Registry, _ sent: SentRequests) {
        self.markup = markup
        app = HyperApp(
          home: URL(string: "https://preview.invalid/")!, transport: NoServer(sent: sent), inputs: registry.inputs,
          catalogs: registry.catalogs, cache: ScreenCache(storage: NoStorage()), openExternally: { _ in true }, isPreview: true)
        app.words = registry.words
        do {
          try app.preview(markup)
          error = nil
        } catch {
          self.error = (error as? Element.ParseError)?.message ?? "\(error)"
        }
      }
    }

    private let registry: Registry
    private let model: Model
    /// The first one, which has what the user entered.
    @State private var kept: Model

    public init(
      _ markup: String, registry: Registry, theme: Theme = Theme(), words: Words = Words(), sent: SentRequests = SentRequests()
    ) {
      var registry = registry
      registry.theme = theme
      registry.words = words
      self.registry = registry
      model = Model(markup, registry, sent)
      _kept = State(initialValue: model)
    }

    public var body: some View {
      let model = kept.markup == model.markup ? kept : model
      let _ = model.app.words = registry.words
      Group {
        if let error = model.error {
          Text(error).font(.caption.monospaced()).foregroundStyle(.red)
        } else if let screen = model.app.single?.root, let content = screen.content {
          if model.markup.isScreen {
            NavigationStack { ScreenView(screen: screen) }
          } else {
            VStack(alignment: .leading, spacing: 12) { Elements(elements: content.children, screen: screen) }
              .bodyFont(.body)
              .background { registry.theme.background }
          }
        }
      }
      .tinted(registry.theme.accent)
      .environment(model.app)
      .environment(\.registry, registry)
      .onChange(of: self.model.markup) { kept = self.model }
    }

    /// Does what a tap on the element with this `id` does, for tests.
    public func tap(_ id: String) async throws {
      let (screen, element) = try find("id", id)
      await model.app.tap(element, on: screen)
    }

    /// Enters a value into the input with this `name`, for tests.
    public func enter(_ value: String, into name: String) async throws {
      let (screen, element) = try find("name", name)
      model.app.enter(value, into: element, on: screen)
      await model.app.finishChanges()
    }

    private func find(_ attribute: String, _ value: String) throws -> (Screen, Element) {
      if let error = model.error { throw NotFound(description: error) }
      guard let screen = model.app.single?.root, let element = screen.content?.first(where: { $0[attribute] == value })
      else { throw NotFound(description: "Nothing has the \(attribute) \(value).") }
      return (screen, element)
    }
  }

  extension String {
    fileprivate var isScreen: Bool { trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<screen") }
  }
#endif
