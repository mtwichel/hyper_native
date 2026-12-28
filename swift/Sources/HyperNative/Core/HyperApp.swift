import Foundation
import OSLog
import Observation

/// Returns the token to send as `Authorization: Bearer`, or nil when nobody is signed in.
///
/// `isRejected` is true after a 401. Then get a new one, even if the old one looks valid.
public typealias BearerToken = @MainActor (_ isRejected: Bool) async throws -> String?

/// The whole app: its shell, every live screen, and the rules in docs/protocol.md for
/// what a response does to them.
@MainActor @Observable
public final class HyperApp {
  private(set) var tabs: [AppTab] = []
  /// Set instead of `tabs` by an app that has none.
  private(set) var single: Layer?
  private(set) var shellError: String?
  private(set) var selectedTab = ""

  @ObservationIgnored let home: URL
  @ObservationIgnored let inputs: [String: @Sendable (Element) -> String]
  @ObservationIgnored private let catalogs: String
  @ObservationIgnored private let transport: any Transport
  @ObservationIgnored private let token: BearerToken?
  /// Whether the first screen of a new shell is loading. That may not answer with yet another shell.
  @ObservationIgnored private var isReplaced = false
  @ObservationIgnored private let openExternally: @MainActor (URL) -> Void
  @ObservationIgnored private var saved: Data?
  @ObservationIgnored private var changes: [Int: Task<Void, Never>] = [:]
  /// How many changes the server has reported, and the latest one of each cache group.
  @ObservationIgnored private var changeCount = 0
  @ObservationIgnored private var changedGroups: [String: Int] = [:]
  /// The change that made everything out of date.
  @ObservationIgnored private var expiry = 0
  @ObservationIgnored private let log = Logger(subsystem: "HyperNative", category: "protocol")

  /// `inputs` maps each input's tag to the value it has when the server gave none.
  init(
    home: URL, transport: any Transport, inputs: [String: @Sendable (Element) -> String],
    catalogs: [String], token: BearerToken? = nil, openExternally: @escaping @MainActor (URL) -> Void
  ) {
    self.token = token
    self.home = home
    self.transport = transport
    self.inputs = inputs
    self.catalogs = catalogs.joined(separator: ", ")
    self.openExternally = openExternally
  }

  // MARK: What is live

  private var baseLayers: [Layer] { single.map { [$0] } ?? tabs.map(\.layer) }
  private var baseLayer: Layer? { single ?? tabs.first { $0.id == selectedTab }?.layer }
  private var liveScreens: [Screen] { baseLayers.flatMap(\.stack).flatMap(\.screens) }
  var visibleScreen: Screen? { baseLayer?.top.visibleScreen }

  /// Nil once the screen has been closed.
  private func layer(of screen: Screen) -> Layer? {
    baseLayers.flatMap(\.stack).first { $0.screens.contains(screen) }
  }

  // MARK: Loading

  /// Pass what `save` returned before the system ended the app, to return to the same place.
  func start(restoring data: Data? = nil) async {
    if let data { saved = data }
    shellError = nil
    do {
      let (data, response) = try await send("GET", home, kind: "app")
      let root = try Element.parse(data)
      guard root.tag == "app" else {
        throw Element.ParseError(message: "\(home) did not answer with an <app>.")
      }
      // With an error, it is not the app that was saved, but a way to sign in.
      let restored = response.statusCode >= 400 ? nil : saved.flatMap { try? JSONDecoder().decode(SavedApp.self, from: $0) }
      await show(shell: root, from: response.url ?? home, restoring: restored)
    } catch {
      shellError = describe(error)
    }
  }

  private func replace(shell: Element, response: HTTPURLResponse) async {
    isReplaced = true
    defer { isReplaced = false }
    await show(shell: shell, from: response.url ?? home)
  }

  private func show(shell: Element, from base: URL, restoring old: SavedApp? = nil) async {
    saved = nil
    tabs = []
    single = nil
    func layer(_ url: URL, tab: String?, title: String? = nil) -> Layer {
      let layer = Layer(root: Screen(url: url, loadingTitle: title))
      if let old = old?.layers.first(where: { $0.tab == tab }) { restore(old, into: layer) }
      return layer
    }
    if let href = shell["href"], let url = resolve(href, from: base) {
      single = layer(url, tab: nil)
    }
    for element in shell.children where element.tag == "tab" {
      guard let id = element.id, let url = element["href"].flatMap({ resolve($0, from: base) }) else {
        log.error("A <tab> needs an id and an href on this server.")
        continue
      }
      tabs.append(AppTab(id: id, element: element, layer: layer(url, tab: id, title: element["title"])))
    }
    selectedTab = (tabs.first { $0.id == old?.tab } ?? tabs.first)?.id ?? ""
    await settle()
  }

  // MARK: Saving

  /// Where the user is and what they have entered, to pass to `start` later.
  func save() -> Data? {
    // Not restored yet, such as when the server could not be reached.
    if baseLayers.isEmpty { return saved }
    let layers =
      single.map { [SavedApp.Layer($0, tab: nil, input: unsent)] }
      ?? tabs.map { SavedApp.Layer($0.layer, tab: $0.id, input: unsent) }
    return try? JSONEncoder().encode(SavedApp(tab: selectedTab, layers: layers))
  }

  /// Input the server does not have. Passwords are never saved.
  private func unsent(on screen: Screen) -> [String: String] {
    guard let content = screen.content else { return screen.restoredInput }
    var input: [String: String] = [:]
    for (element, _, key) in fields(in: content) {
      let isSent = element.request.map { $0.0 != "GET" } ?? false
      let value = value(of: element, on: screen)
      if !isSent, element["kind"] != "password", value != screen.loadedInput[key] { input[key] = value }
    }
    return input
  }

  /// Screens load when the user sees them, like any others. The root keeps its URL, since
  /// the shell knows best where a tab starts.
  private func restore(_ old: SavedApp.Layer, into layer: Layer) {
    layer.root.restoredInput = old.screens.first?.input ?? [:]
    layer.path = old.screens.dropFirst().compactMap(restored)
    guard let sheet = old.presented, let root = sheet.screens.first.flatMap(restored) else { return }
    let presented = Layer(root: root, style: sheet.isCover ? .cover : .sheet, parent: layer)
    restore(sheet, into: presented)
    layer.presented = presented
  }

  private func restored(_ old: SavedApp.Screen) -> Screen? {
    guard let url = resolve(old.url.absoluteString, from: home) else { return nil }
    let screen = Screen(url: url, loadingTitle: old.title)
    screen.restoredInput = old.input
    return screen
  }

  /// Loads the visible screen if it never was, or if a change made it out of date.
  /// Runs after everything that can reveal a screen.
  private func settle() async {
    guard let screen = visibleScreen else { return }
    if screen.phase == .idle || screen.isStale { await load(screen) }
  }

  /// Pass how long the app was in the background. After a while, other people and devices have
  /// changed things that no response told this app about.
  func comeBack(after time: Duration) async {
    guard time >= .seconds(60) else { return }
    changeCount += 1
    expiry = changeCount
    for screen in liveScreens { screen.isStale = true }
    await settle()
  }

  /// Fetches a screen, keeping what it shows and what the user has typed meanwhile.
  func load(_ screen: Screen) async {
    screen.latestLoad += 1
    let load = screen.latestLoad
    let start = changeCount
    let isRefresh = screen.content != nil
    if !isRefresh { screen.phase = .loading }
    do {
      let (data, response) = try await send("GET", screen.url, kind: "screen")
      guard load == screen.latestLoad else { return }
      let root = try document(data, response)
      if root.tag == "app", !isReplaced {
        // An older screen may still be loading when the user has already signed in again.
        if layer(of: screen) != nil { await replace(shell: root, response: response) }
        return
      }
      guard root.tag == "screen" else {
        throw Element.ParseError(message: "\(screen.url) answered with <\(root.tag)>, not a <screen>.")
      }
      if isRefresh, response.statusCode >= 400 { throw URLError(.badServerResponse) }
      show(root, on: screen, response: response, asOf: start, keepingDrafts: isRefresh)
      screen.loadedInput = Dictionary(
        fields(in: root).map { ($0.key, initialValue(of: $0.element)) }, uniquingKeysWith: { _, last in last })
      // Something changed on the way here.
      if screen.isStale, screen === visibleScreen {
        await self.load(screen)
        return
      }
      // The screen lists everything, but the user is still searching.
      if let search = root.first(where: { $0.tag == "search" }), screen.drafts[search.uid]?.isEmpty == false {
        await perform(search, on: screen, replacesEarlier: true)
      }
    } catch {
      guard load == screen.latestLoad else { return }
      let message = describe(error)
      if isRefresh { log.error("\(message, privacy: .public)") } else { screen.phase = .failed(message) }
    }
  }

  /// `start` is the `changeCount` when the request was sent.
  private func show(
    _ root: Element, on screen: Screen, response: HTTPURLResponse, asOf start: Int, keepingDrafts: Bool
  ) {
    var drafts: [Int: String] = [:]
    if keepingDrafts, let old = screen.content {
      let typed = fields(in: old).compactMap { field -> (String, String)? in
        // An input that saves itself has nothing to keep once the server has answered.
        let isSaved = (field.element.request?.method ?? "GET") != "GET" && changes[field.element.uid] == nil
        return isSaved ? nil : screen.drafts[field.element.uid].map { (field.key, $0) }
      }
      let byKey = Dictionary(typed, uniquingKeysWith: { first, _ in first })
      for field in fields(in: root) { drafts[field.element.uid] = byKey[field.key] }
    }
    if screen.content == nil {
      for field in fields(in: root) { drafts[field.element.uid] = screen.restoredInput[field.key] }
      screen.restoredInput = [:]
    }
    screen.drafts = drafts
    screen.content = root
    screen.groups = response.quotedList("Cache-Groups")
    screen.isStale = expiry > start || screen.groups.contains { changedGroups[$0, default: 0] > start }
    screen.phase = .loaded
  }

  // MARK: What the user does

  /// Runs a control, asking its `confirm` question first.
  func tap(_ element: Element, on screen: Screen) async {
    if element["confirm"] != nil {
      screen.confirming = element
    } else {
      await perform(element, on: screen)
    }
  }

  /// Stores what the user entered, and runs the input's control if it has one.
  func enter(_ value: String, into element: Element, on screen: Screen, delay: Duration = .zero) {
    guard screen.drafts[element.uid] != value else { return }
    screen.drafts[element.uid] = value
    guard element.request != nil, element.trigger == nil || element.trigger == .change else { return }
    changes[element.uid]?.cancel()
    changes[element.uid] = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await perform(element, on: screen, replacesEarlier: true)
      if !Task.isCancelled { changes[element.uid] = nil }
    }
  }

  func appear(_ element: Element, on screen: Screen) async {
    guard screen.appeared.insert(element.uid).inserted else { return }
    await perform(element, on: screen)
  }

  /// One round of `trigger="every 5s"`.
  func poll(_ element: Element, on screen: Screen) async {
    if screen === visibleScreen { await perform(element, on: screen) }
  }

  // These change at once, since SwiftUI reads the value back straight away. The task
  // ends when the screen they reveal is up to date.

  @discardableResult
  func select(tab: String) -> Task<Void, Never> {
    if tabs.contains(where: { $0.id == tab }) { selectedTab = tab }
    return Task { await settle() }
  }

  /// For native gestures: swiping back, or tapping the back button.
  @discardableResult
  func setPath(_ path: [Screen], of layer: Layer) -> Task<Void, Never> {
    layer.path = path
    return Task { await settle() }
  }

  /// For native gestures: swiping a sheet down.
  @discardableResult
  func dismiss(over layer: Layer) -> Task<Void, Never> {
    layer.presented = nil
    return Task { await settle() }
  }

  // MARK: Running a control

  func perform(_ element: Element, on screen: Screen, replacesEarlier: Bool = false) async {
    if let scope = element.close {
      close(scope, from: screen)
      await settle()
      return
    }

    var control = element
    if let id = element["submit"] {
      guard let form = form(id, around: element, in: screen) else {
        log.error("No form to submit: \(id, privacy: .public)")
        return
      }
      control = form
    }
    guard let (method, address) = control.request else { return }

    if control.open == .browser {
      if let url = URL(string: address, relativeTo: screen.url)?.absoluteURL,
        ["http", "https"].contains(url.scheme)
      {
        openExternally(url)
      }
      return
    }
    guard var url = resolve(address, from: screen.url) else {
      log.error("Not on this server: \(address, privacy: .public)")
      return
    }

    let values = submitted(by: control, on: screen)
    var body: String?
    if method != "GET" {
      body = FormEncoding.encode(values)
    } else if !values.isEmpty {
      url = url.adding(query: FormEncoding.encode(values))
    }

    if method == "GET", control.open != nil || control["target"] == nil {
      // A second tap while the first is still animating.
      guard screen === visibleScreen else { return }
      await open(url, as: control.open ?? .push, from: screen, title: element["loading-title"])
      return
    }

    if !replacesEarlier, screen.busy.contains(element.uid) { return }
    screen.busy.insert(element.uid)
    defer { screen.busy.remove(element.uid) }
    let start = changeCount
    do {
      let (data, response) = try await send(method, url, kind: "fragment", body: body)
      try Task.checkCancellation()
      try await apply(data, response, method: method, sentAt: start, from: control, on: screen)
    } catch is CancellationError {
    } catch let error as URLError where error.code == .cancelled {
    } catch {
      // A failed poll will try again by itself.
      if case .every = control.trigger { return }
      screen.errorMessage = describe(error)
    }
  }

  private func apply(
    _ data: Data, _ response: HTTPURLResponse, method: String, sentAt start: Int, from control: Element,
    on screen: Screen
  ) async throws {
    var updates: [Element] = []
    var content: [Element] = []
    var newScreen: Element?

    if data.isEmpty {
      guard response.statusCode < 400 else { throw URLError(.badServerResponse) }
    } else {
      let root = try document(data, response)
      switch root.tag {
      case "app":
        if response.statusCode != 401 || layer(of: screen) != nil { await replace(shell: root, response: response) }
        return
      case "screen": newScreen = root
      case "response": flatten(root, updates: &updates, content: &content)
      case "update": updates = [root]
      default: content = [root]
      }
    }

    // 1. The control's own target, then out-of-band updates.
    let style = control["swap"].flatMap(SwapStyle.init) ?? .outer
    let succeeded = response.statusCode < 400
    if !content.isEmpty || (style == .delete && succeeded),
      let target = control["target"].flatMap({ Target($0, on: control) })
    {
      if screen.content?.swap(target, style, with: content) != true {
        log.error("No target \(control["target"] ?? "", privacy: .public) on \(screen.url, privacy: .public)")
      }
    }
    for update in updates { applyEverywhere(update) }

    var start = start
    if succeeded, method != "GET" {
      let groups = response.quotedList("Cache-Group-Invalidation")
      changeCount += 1
      for group in groups { changedGroups[group] = changeCount }
      // What it brings along already has the change.
      start = changeCount
      for live in liveScreens where !live.groups.isDisjoint(with: groups) { live.isStale = true }
    }

    // 2. A whole screen.
    if let newScreen {
      if let style = control.open, let destination = place(style, from: screen, url: response.url ?? screen.url) {
        show(newScreen, on: destination, response: response, asOf: start, keepingDrafts: false)
      } else {
        show(newScreen, on: screen, response: response, asOf: start, keepingDrafts: false)
      }
    }

    // 3. Navigation: close, tab, open.
    if let scope = response.value(forHTTPHeaderField: "Nav-Close").flatMap(CloseScope.init) {
      close(scope, from: screen)
    }
    if let tab = response.value(forHTTPHeaderField: "Nav-Tab"), tabs.contains(where: { $0.id == tab }) {
      selectedTab = tab
    }
    if let parts = response.value(forHTTPHeaderField: "Nav-Open")?.split(separator: " ", maxSplits: 1),
      parts.count == 2, let style = OpenStyle(rawValue: String(parts[0])),
      let url = resolve(String(parts[1]), from: response.url ?? screen.url), let from = visibleScreen
    {
      await open(url, as: style, from: from, title: nil)
    }
    await settle()
  }

  /// A `<response>` may hold others, so servers can compose them.
  private func flatten(_ response: Element, updates: inout [Element], content: inout [Element]) {
    for child in response.children {
      switch child.tag {
      case "response": flatten(child, updates: &updates, content: &content)
      case "update": updates.append(child)
      default: content.append(child)
      }
    }
  }

  private func applyEverywhere(_ update: Element) {
    for screen in liveScreens { screen.content?.apply(update: update) }
    guard let target = update["target"], target.hasPrefix("#tab-") else { return }
    for tab in tabs where "#tab-\(tab.id)" == target {
      for (name, value) in update.attributes where name != "target" {
        tab.element.attributes[name] = value.isEmpty ? nil : value
      }
    }
  }

  // MARK: Navigation

  private func open(_ url: URL, as style: OpenStyle, from screen: Screen, title: String?) async {
    guard let destination = place(style, from: screen, url: url, title: title) else { return }
    await load(destination)
  }

  /// Makes room for a screen that opens from another one. Nil if that one has closed.
  private func place(_ style: OpenStyle, from screen: Screen, url: URL, title: String? = nil) -> Screen? {
    guard let layer = layer(of: screen) else { return nil }
    let destination = Screen(url: url, loadingTitle: title)
    switch style {
    case .push:
      layer.path.append(destination)
    case .sheet, .cover:
      layer.presented = Layer(root: destination, style: style == .sheet ? .sheet : .cover, parent: layer)
    case .replace:
      screen.url = url
      screen.content = nil
      screen.loadingTitle = title
      return screen
    case .browser:
      return nil
    }
    return destination
  }

  private func close(_ scope: CloseScope, from screen: Screen) {
    guard let layer = layer(of: screen) else { return }
    switch scope {
    case .screen:
      if let index = layer.path.firstIndex(of: screen) {
        layer.path.removeSubrange(index...)
        layer.presented = nil
      } else {
        layer.parent?.presented = nil
      }
    case .sheet:
      layer.parent?.presented = nil
    case .root:
      var base = layer
      while let parent = base.parent { base = parent }
      base.presented = nil
      base.path = []
    }
  }

  // MARK: Forms

  /// What an input shows: the user's draft, or else the server's value.
  func value(of element: Element, on screen: Screen) -> String {
    screen.drafts[element.uid] ?? initialValue(of: element)
  }

  private func initialValue(of element: Element) -> String {
    element["value"] ?? inputs[element.tag]?(element) ?? ""
  }

  /// Every input, with a key that is the same after the server sends the form again.
  private func fields(in root: Element, form: String = "") -> [(element: Element, name: String, key: String)] {
    var found: [(element: Element, name: String, key: String)] = []
    if inputs[root.tag] != nil, let name = root["name"] {
      found.append((root, name, "\(form)/\(name)"))
    }
    let form = root.tag == "form" ? root.id ?? "form" : form
    for child in root.children {
      // Not on screen, since the app knows the input it stands in for.
      if child.tag == "fallback", inputs[root.tag] != nil { continue }
      found += fields(in: child, form: form)
    }
    return found
  }

  private func submitted(by control: Element, on screen: Screen) -> [(name: String, value: String)] {
    fields(in: control.tag == "form" ? control : control.withoutChildren)
      .map { ($0.name, value(of: $0.element, on: screen)) }
  }

  /// The form with an id, or the closest one around an element when `id` is empty or "true".
  private func form(_ id: String, around element: Element, in screen: Screen) -> Element? {
    let isAround = id.isEmpty || id == "true"
    var candidates = [screen.content].compactMap { $0 }
    var found: Element?
    while let next = candidates.popLast() {
      if next.tag == "form",
        isAround ? next.contains(where: { $0.uid == element.uid }) : next.id == id
      {
        found = next
      }
      candidates += next.children
    }
    return found
  }

  // MARK: Requests

  /// Nil for anything outside the app's own origin.
  private func resolve(_ address: String, from base: URL) -> URL? {
    guard let url = URL(string: address, relativeTo: base)?.absoluteURL,
      url.scheme == home.scheme, url.host() == home.host(), url.port == home.port
    else { return nil }
    return url
  }

  private func send(
    _ method: String, _ url: URL, kind: String, body: String? = nil
  ) async throws -> (Data, HTTPURLResponse) {
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/vnd.hyper+xml", forHTTPHeaderField: "Accept")
    request.setValue(kind, forHTTPHeaderField: "Hyper-Request")
    request.setValue("ios", forHTTPHeaderField: "Hyper-Platform")
    request.setValue(catalogs, forHTTPHeaderField: "Hyper-Catalogs")
    if let body {
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = Data(body.utf8)
    }
    let token = try await token?(false)
    request.setValue(token.map { "Bearer \($0)" }, forHTTPHeaderField: "Authorization")
    var (data, response) = try await transport.send(request)
    if response.statusCode == 401, let new = await newToken(), new != token {
      request.setValue("Bearer \(new)", forHTTPHeaderField: "Authorization")
      (data, response) = try await transport.send(request)
    }
    // A redirect may have led away from the app's own server.
    if let final = response.url, resolve(final.absoluteString, from: home) == nil {
      throw URLError(.badServerResponse)
    }
    return (data, response)
  }

  private func newToken() async -> String? {
    do {
      return try await token?(true)
    } catch {
      // The user has to sign in again, which is what the response is about.
      log.error("No new token: \(error, privacy: .public)")
      return nil
    }
  }

  /// Markup is used whatever its status. Other bodies, such as a proxy's error page, are not.
  private func document(_ data: Data, _ response: HTTPURLResponse) throws -> Element {
    guard response.mimeType == "application/vnd.hyper+xml" else { throw URLError(.badServerResponse) }
    return try Element.parse(data)
  }

  private func describe(_ error: any Error) -> String {
    if let error = error as? Element.ParseError {
      log.error("\(error.message, privacy: .public)")
      #if DEBUG
        return error.message
      #else
        return "Something went wrong. Please try again."
      #endif
    }
    switch (error as? URLError)?.code {
    case .notConnectedToInternet, .cannotConnectToHost, .networkConnectionLost, .timedOut, .cannotFindHost:
      return "Can't reach the server. Check your connection and try again."
    default:
      return "Something went wrong. Please try again."
    }
  }
}

extension Element {
  fileprivate var withoutChildren: Element {
    var copy = self
    copy.children = []
    return copy
  }
}

extension URL {
  fileprivate func adding(query: String) -> URL {
    guard var parts = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return self }
    parts.percentEncodedQuery = [parts.percentEncodedQuery, query].compactMap { $0 }.joined(separator: "&")
    return parts.url ?? self
  }
}
