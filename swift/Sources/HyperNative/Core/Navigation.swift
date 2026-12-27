import Foundation
import Observation

/// One live screen: what the server sent, and what the user has done to it since.
@MainActor @Observable
public final class Screen: Identifiable, Hashable {
  enum Phase: Equatable {
    case idle, loading, loaded
    case failed(String)
  }

  /// The last URL in the chain, when the server redirected.
  public internal(set) var url: URL
  var phase = Phase.idle
  var content: Element?
  /// Shown until the server's own title arrives.
  var loadingTitle: String?
  /// The cache groups the server put this screen in.
  var groups: Set<String> = []
  var isStale = false

  /// What the user entered, by the input's `uid`.
  var drafts: [Int: String] = [:]
  /// Input from before the app was restored, by field key, until the inputs arrive.
  @ObservationIgnored var restoredInput: [String: String] = [:]
  /// What the inputs held when the screen loaded, by field key.
  @ObservationIgnored var loadedInput: [String: String] = [:]
  /// Controls with a request running, by `uid`.
  var busy: Set<Int> = []
  /// Elements whose `appear` has already fired, by `uid`.
  @ObservationIgnored var appeared: Set<Int> = []
  @ObservationIgnored var latestLoad = 0

  /// A control waiting for the user to answer its `confirm` question.
  var confirming: Element?
  var errorMessage: String?

  init(url: URL, loadingTitle: String? = nil) {
    self.url = url
    self.loadingTitle = loadingTitle
  }

  var title: String { content?["title"] ?? loadingTitle ?? "" }

  nonisolated public static func == (a: Screen, b: Screen) -> Bool { a === b }
  nonisolated public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// A navigation stack, and the sheet on top of it, which is another layer.
@MainActor @Observable
final class Layer: Identifiable {
  enum Style { case base, sheet, cover }

  let style: Style
  let root: Screen
  var path: [Screen] = []
  var presented: Layer?
  @ObservationIgnored weak var parent: Layer?

  init(root: Screen, style: Style = .base, parent: Layer? = nil) {
    self.root = root
    self.style = style
    self.parent = parent
  }

  var screens: [Screen] { [root] + path }
  var top: Layer { presented?.top ?? self }
  var visibleScreen: Screen { path.last ?? root }

  /// This layer and every sheet above it.
  var stack: [Layer] { [self] + (presented?.stack ?? []) }
}

@MainActor @Observable
final class AppTab: Identifiable {
  let id: String
  var element: Element
  let layer: Layer

  init(id: String, element: Element, layer: Layer) {
    self.id = id
    self.element = element
    self.layer = layer
  }
}
