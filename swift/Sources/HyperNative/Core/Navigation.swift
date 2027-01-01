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
  /// Where the content came from.
  struct Origin {
    /// The cache groups the server put this screen in.
    var groups: Set<String> = []
    var madeAt = Date.distantPast
    var etag: String?
    /// Whether it is a copy that the server has not confirmed.
    var isCopy = false
    /// Of the answer, unless it is a copy.
    var status: Int?
  }
  @ObservationIgnored var origin = Origin()
  /// Whether the content is still just as the server sent it.
  @ObservationIgnored var isUntouched = true
  @ObservationIgnored var isStale = false
  /// When the content was made, if the server can't be reached for anything newer.
  var outdatedSince: Date?

  /// Which sections the user has opened and closed.
  let sections = OpenSections()

  /// What the user entered, by the input's `uid`.
  var drafts: [Int: String] = [:]
  /// The files the user chose, by the input's `uid`. Its draft is the file's name.
  var files: [Int: PickedFile] = [:]
  /// Images that are being made smaller, by field key. False once one turns out to be too large.
  @ObservationIgnored var shrinking: [String: Task<Bool, Never>] = [:]
  /// How much of them has been sent, from 0 to 1, by the input's `uid`.
  var progress: [Int: Double] = [:]
  /// Input from before the app was restored, by field key, until the inputs arrive.
  @ObservationIgnored var restoredInput: [String: String] = [:]
  /// What the inputs held when the screen loaded, by field key.
  @ObservationIgnored var loadedInput: [String: String] = [:]
  /// Inputs that the user has changed since the form was last saved, by field key.
  var edited: Set<String> = []
  /// What a form held when it was last sent with success since the screen loaded, by field key.
  var savedInput: [String: String] = [:]
  /// What to do once the user agrees to lose that, and the button that says so.
  @ObservationIgnored var leaving: (uid: Int, go: @MainActor () -> Void)?
  /// Controls with a request running, by `uid`.
  var busy: Set<Int> = []
  /// What controls with `select` show until they are answered.
  var guesses = Guesses()
  /// Elements whose `appear` has already fired, by `uid`.
  @ObservationIgnored var appeared: Set<Int> = []
  /// Elements that do something when their time is up, by `uid`.
  var timers = ScreenTimers()
  @ObservationIgnored var latestLoad = 0
  /// Whether it was opened by its address, and so may stand in for a sheet.
  @ObservationIgnored var isLinked = false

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
  /// How often the user went back but the app did not, so that the native stack looks again.
  var refusals = 0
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
  /// Where the server said it starts.
  let url: URL
  var element: Element
  let layer: Layer

  init(id: String, url: URL, element: Element, layer: Layer) {
    self.id = id
    self.url = url
    self.element = element
    self.layer = layer
  }
}
