import Foundation
import OSLog
import Observation

/// Returns the token to send as `Authorization: Bearer`, or nil when nobody is signed in.
///
/// `isRejected` is true after a 401. Then get a new one, even if the old one looks valid.
public typealias BearerToken = @MainActor (_ isRejected: Bool) async throws -> String?

/// Returns the token that the server needs to send this device a notification, or nil without the user's
/// permission.
///
/// Only when `mayAsk` is true may it ask the user for that.
public typealias PushToken = @MainActor (_ mayAsk: Bool) async throws -> String?

/// Told what happens in the client, for the app's own analytics or crash reports.
public typealias OnEvent = @MainActor (HyperEvent) -> Void

/// The whole app: its shell, every live screen, and the rules in docs/protocol.md for
/// what a response does to them.
@MainActor @Observable
public final class HyperApp {
  private(set) var tabs: [AppTab] = []
  /// Set instead of `tabs` by an app that has none.
  private(set) var single: Layer?
  /// What stays beside the tabs. Its elements are drawn as those of a screen, but it is not one: it is in no
  /// layer, and what its controls open, close or say is about the visible screen.
  private(set) var accessory: Screen?
  private(set) var shellError: String?
  private(set) var selectedTab = ""
  /// The latest thing to tell the user briefly.
  private(set) var message: Message?

  /// What the server has changed about the app's own theme.
  private(set) var theme = ServerTheme()

  @ObservationIgnored let home: URL
  @ObservationIgnored let inputs: [String: @Sendable (Element) -> String]
  @ObservationIgnored private let catalogs: String
  @ObservationIgnored private let device: @MainActor () -> Device
  @ObservationIgnored private let transport: any Transport
  @ObservationIgnored private let token: BearerToken?
  @ObservationIgnored private let push: PushToken?
  @ObservationIgnored private let onEvent: OnEvent?
  /// The last screen that `onEvent` was told about.
  @ObservationIgnored private var shown: Screen?
  /// Where this shell takes the token for notifications, and the one it has.
  @ObservationIgnored private var pushURL: URL?
  @ObservationIgnored private var pushToken: String?
  /// Where this shell has its theme, the last one that arrived, and how many were asked for.
  @ObservationIgnored private var themeURL: URL?
  @ObservationIgnored private var savedTheme: SavedTheme?
  @ObservationIgnored private var themeCount = 0
  @ObservationIgnored private let cache: ScreenCache
  /// How long to wait for the server before a copy is shown instead.
  @ObservationIgnored private let patience: Duration
  /// Whether the last request had a token.
  @ObservationIgnored private var sentToken = false
  /// Counts shells, and says which of them came from the cache.
  @ObservationIgnored private var shellVersion = 0
  @ObservationIgnored private var copiedShell = -1
  /// Where `single` started.
  @ObservationIgnored private var singleURL: URL?
  /// Whether the first screen of a new shell is loading. That may not answer with yet another shell.
  @ObservationIgnored private var isReplaced = false
  @ObservationIgnored private let schemes: Schemes
  /// False if nothing could open it.
  @ObservationIgnored private let openExternally: @MainActor (URL) async -> Bool
  @ObservationIgnored private let share: @MainActor (Shared) -> Void
  @ObservationIgnored private let copy: @MainActor (String) -> Void
  @ObservationIgnored private let signIn: @MainActor (URL) async -> SignIn.Result
  @ObservationIgnored private let signal: @MainActor (Signal) -> Void
  /// Nil in an app that can't remind the user.
  @ObservationIgnored private let reminders: (any ReminderCenter)?
  @ObservationIgnored private let locate: @MainActor (_ isPrecise: Bool) async -> Location
  @ObservationIgnored private var latestSignIn = 0
  @ObservationIgnored private var saved: Data?
  /// An address to open, until the server has answered it with something else than a way to sign in.
  @ObservationIgnored private var link: (url: URL, isRefused: Bool)?
  @ObservationIgnored private var changes: [Int: Task<Void, Never>] = [:]
  /// The last suggestion with a request that the user chose, by the `uid` of its field.
  @ObservationIgnored private var choices: [Int: Int] = [:]
  /// How many changes the server has reported, and the latest one of each cache group.
  @ObservationIgnored private var changeCount = 0
  @ObservationIgnored private var changedGroups: [String: Int] = [:]
  /// The change that made everything out of date.
  @ObservationIgnored private var expiry = 0
  /// Whether there is no server. Then nothing is asked, and no screen opens.
  @ObservationIgnored private let isPreview: Bool
  @ObservationIgnored private let log = Logger(subsystem: "HyperNative", category: "protocol")

  /// The tags that have a component, whose `<fallback>` is not shown.
  @ObservationIgnored var components: Set<String> = []

  /// `inputs` maps each input's tag to the value it has when the server gave none.
  let uploader: Uploader
  /// What the server calls the files that were uploaded, until their form is saved.
  @ObservationIgnored var references: [URL: String] = [:]

  init(
    home: URL, transport: any Transport, inputs: [String: @Sendable (Element) -> String],
    catalogs: [String], device: @escaping @MainActor () -> Device = { Device() },
    token: BearerToken? = nil, push: PushToken? = nil, onEvent: OnEvent? = nil, cache: ScreenCache, patience: Duration = .seconds(5),
    uploader: @escaping Uploader = uploadFile, schemes: Set<String> = [],
    openExternally: @escaping @MainActor (URL) async -> Bool,
    share: @escaping @MainActor (Shared) -> Void = { _ in }, copy: @escaping @MainActor (String) -> Void = { _ in },
    signIn: @escaping @MainActor (URL) async -> SignIn.Result = { _ in .failed },
    signal: @escaping @MainActor (Signal) -> Void = { _ in },
    locate: @escaping @MainActor (_ isPrecise: Bool) async -> Location = { _ in .unavailable },
    reminders: (any ReminderCenter)? = nil,
    isPreview: Bool = false
  ) {
    self.isPreview = isPreview
    self.cache = cache
    self.patience = patience
    self.uploader = uploader
    self.token = token
    self.push = push
    self.onEvent = onEvent
    self.device = device
    self.home = home
    self.transport = transport
    self.inputs = inputs
    self.catalogs = catalogs.joined(separator: ", ")
    self.schemes = Schemes(schemes)
    self.openExternally = openExternally
    self.share = share
    self.copy = copy
    self.signIn = signIn
    self.signal = signal
    self.locate = locate
    self.reminders = reminders
  }

  // MARK: What the app is told

  func tell(_ kind: HyperEvent.Kind, _ url: URL, method: String? = nil, status: Int? = nil, id: String? = nil) {
    onEvent?(HyperEvent(kind: kind, url: url.withoutQuery, method: method, status: status, id: id))
  }

  /// Tells about the visible screen once it has something to show, and again after another one did.
  private func tellShown() {
    guard let screen = visibleScreen, screen.content != nil, screen !== shown else { return }
    shown = screen
    tell(.screen, screen.url, status: screen.origin.status)
  }

  private func tellUsed(_ element: Element, control: Element, on screen: Screen) {
    let request = control.request
    let url = request.flatMap { URL(string: $0.url, relativeTo: screen.url)?.absoluteURL } ?? under(screen).url
    tell(.control, url, method: request?.method, id: element.id)
  }

  /// For an answer that says it is fine but isn't.
  private func unusable(_ response: HTTPURLResponse, _ error: any Error) -> any Error {
    if response.statusCode < 400 { tell(.failure, response.url ?? home, status: response.statusCode) }
    return error
  }

  // MARK: What is live

  private var baseLayers: [Layer] { single.map { [$0] } ?? tabs.map(\.layer) }
  private var baseLayer: Layer? { single ?? tabs.first { $0.id == selectedTab }?.layer }
  private var liveScreens: [Screen] { baseLayers.flatMap(\.stack).flatMap(\.screens) }
  var visibleScreen: Screen? { baseLayer?.top.visibleScreen }
  /// The one that is under any sheets.
  var baseScreen: Screen? { baseLayer?.visibleScreen }

  /// The visible screen for the accessory, or else the screen itself.
  func under(_ screen: Screen) -> Screen { screen === accessory ? visibleScreen ?? screen : screen }

  /// Nil once the screen has been closed.
  private func layer(of screen: Screen) -> Layer? {
    let screen = under(screen)
    return baseLayers.flatMap(\.stack).first { $0.screens.contains(screen) }
  }

  private func say(_ message: Message?) {
    if let message { self.message = message }
  }

  /// The message has been on screen long enough.
  func finish(_ message: Message) {
    if self.message == message { self.message = nil }
  }

  // MARK: Loading

  /// Pass what `save` returned before the system ended the app, to return to the same place.
  func start(restoring data: Data? = nil) async {
    if let data { saved = data }
    if link == nil, let url = readSaved()?.link.flatMap(address) { link = (url, false) }
    shellError = nil
    if themeCount == 0, let saved = await cache.theme(), themeCount == 0 { show(saved) }
    await cache.open(for: reader)
    let found = await copy("app", home)
    let use = found?.copy.use(at: cache.now())
    if let found, use == .fresh || use == .whileRevalidating, showShell(from: found) {
      if use == .fresh { return await settle() }
      async let screens: Void = settle()
      await loadShell(found)
      return await screens
    }
    let cover = Task {
      try await Task.sleep(for: patience)
      if let found, baseLayers.isEmpty, found.copy.canCover(at: cache.now()), showShell(from: found) {
        // On its own, so that it goes on when the shell arrives.
        Task { await settle() }
      }
    }
    await loadShell(found)
    cover.cancel()
  }

  /// Fetches the shell. If a copy of it is showing already, the user keeps their place.
  private func loadShell(_ found: (copy: Copy, data: Data)?) async {
    /// Whether what shows is a copy. If it is neither that nor nothing, someone has signed in or out.
    var isCopy: Bool { shellVersion == copiedShell && !baseLayers.isEmpty }
    let since = cache.clock
    do {
      let (data, response) = try await send("GET", home, kind: "app", etag: found?.copy.etag)
      guard isCopy || baseLayers.isEmpty else { return }
      var root: Element
      if response.statusCode == 304, let found {
        _ = cache.confirm(found.copy, response, since: since)
        root = try Element.parse(found.data)
      } else {
        if Self.outages.contains(response.statusCode), isCopy || found?.copy.canCover(at: cache.now()) == true {
          throw Outage()
        }
        root = try document(data, response)
      }
      guard root.tag == "app" else {
        throw unusable(response, Element.ParseError(message: "\(home) did not answer with an <app>."))
      }
      let base = response.url ?? home
      if response.statusCode == 401 {
        forgetUser()
        if isCopy { return await replace(shell: root, response: response) }
      } else if response.statusCode >= 400 {
        cache.delete("app", home)
      } else {
        if response.statusCode == 200 {
          cache.store("app", asked: home, response, data, since: since, withToken: sentToken)
        }
        if isCopy { return await update(shell: root, from: base) }
      }
      // With an error, it is not the app that was saved, but a way to sign in.
      let restored = response.statusCode >= 400 ? nil : readSaved()
      build(shell: root, from: base, isSignedOut: response.statusCode >= 400, restoring: restored)
      await settle()
    } catch {
      guard isCopy || baseLayers.isEmpty else { return }
      if isOutage(error) {
        if isCopy { return }
        if let found, found.copy.canCover(at: cache.now()), showShell(from: found) { return await settle() }
      } else {
        cache.delete("app", home)
        tabs = []
        single = nil
      }
      shellError = describe(error)
    }
  }

  /// False if the copy can't be read.
  private func showShell(from found: (copy: Copy, data: Data)) -> Bool {
    guard let root = try? Element.parse(found.data), root.tag == "app" else { return false }
    build(shell: root, from: found.copy.url, restoring: readSaved())
    copiedShell = shellVersion
    return true
  }

  /// Nothing of theirs stays on the device.
  private func forgetUser() {
    cache.clear()
    reminders?.removeAll()
  }

  private func replace(shell: Element, response: HTTPURLResponse) async {
    // Someone else may be signed in now.
    forgetUser()
    build(shell: shell, from: response.url ?? home, isSignedOut: response.statusCode >= 400)
    isReplaced = true
    defer { isReplaced = false }
    await settle()
  }

  private func build(shell: Element, from base: URL, isSignedOut: Bool = false, restoring old: SavedApp? = nil) {
    saved = nil
    shellVersion += 1
    func layer(_ url: URL, tab: String?, title: String? = nil) -> Layer {
      let layer = Layer(root: Screen(url: url, loadingTitle: title))
      if let old = old?.layers.first(where: { $0.tab == tab }) { restore(old, into: layer) }
      return layer
    }
    singleURL = shell["href"].flatMap { resolve($0, from: base) }
    single = singleURL.map { layer($0, tab: nil) }
    tabs = tabs(in: shell, from: base).map { id, element, url in
      AppTab(id: id, url: url, element: element, layer: layer(url, tab: id, title: element["title"]))
    }
    accessory = accessory(in: shell, from: base)
    selectedTab = (tabs.first { $0.id == old?.tab } ?? tabs.first)?.id ?? ""
    if let link {
      // The server has the last word on who may see an address, so it is asked once, whoever is signed in.
      if !isSignedOut || !link.isRefused { follow(link.url) }
    } else if old == nil, let start = shell["start"].flatMap({ resolve($0, from: base) }) {
      follow(start)
    }
    pushURL = shell["push"].flatMap { resolve($0, from: base) }
    pushToken = nil
    refreshPush()
    findTheme(shell["theme"].flatMap { resolve($0, from: base) })
  }

  private func accessory(in shell: Element, from base: URL) -> Screen? {
    shell.children.first { $0.tag == "accessory" }.map {
      let screen = Screen(url: base)
      screen.content = $0
      return screen
    }
  }

  private func tabs(in shell: Element, from base: URL) -> [(String, Element, URL)] {
    var ids: Set<String> = []
    return shell.children.filter { $0.tag == "tab" }.compactMap { element in
      guard let id = element.id, let url = element["href"].flatMap({ resolve($0, from: base) }) else {
        log.error("A <tab> needs an id and an href on this server.")
        return nil
      }
      // UIKit stops an app that has two.
      guard ids.insert(id).inserted else {
        log.error("Two tabs have the id \(id, privacy: .public), so only the first is shown.")
        return nil
      }
      return (id, element, url)
    }
  }

  /// Puts a newer shell in place of a copy. Tabs that are still there keep their stacks.
  private func update(shell: Element, from base: URL) async {
    let url = shell["href"].flatMap { resolve($0, from: base) }
    if url != singleURL {
      build(shell: shell, from: base)
    } else if url == nil {
      tabs = tabs(in: shell, from: base).map { id, element, url in
        if let tab = tabs.first(where: { $0.id == id && $0.url == url }) {
          tab.element = element
          return tab
        }
        return AppTab(id: id, url: url, element: element, layer: Layer(root: Screen(url: url, loadingTitle: element["title"])))
      }
      if !tabs.contains(where: { $0.id == selectedTab }) { selectedTab = tabs.first?.id ?? "" }
    }
    let beside = accessory(in: shell, from: base)
    if let accessory, let beside {
      // One that has changed meanwhile is newer than this answer.
      if accessory.isUntouched { accessory.content = beside.content }
    } else {
      accessory = beside
    }
    let push = shell["push"].flatMap { resolve($0, from: base) }
    if push != pushURL {
      pushURL = push
      pushToken = nil
      refreshPush()
    }
    let theme = shell["theme"].flatMap { resolve($0, from: base) }
    if theme != themeURL { findTheme(theme) }
    await settle()
  }

  /// Shows markup that came from no server, which is a `<screen>` or what one can hold.
  func preview(_ markup: String) throws {
    var root = try Element.parse(Data("<screen>\(markup)</screen>".utf8))
    if let only = root.children.first, only.tag == "screen" { root = only }
    let screen = Screen(url: home)
    single = Layer(root: screen)
    show(root, on: screen, from: Screen.Origin(), asOf: changeCount, isLoad: true)
  }

  /// Waits for the requests of inputs that save themselves.
  func finishChanges() async {
    for change in changes.values { await change.value }
  }

  // MARK: The theme

  /// Fetches the theme at `url` behind what shows. Nil goes back to the app's own.
  private func findTheme(_ url: URL?) {
    themeURL = url
    themeCount += 1
    guard let url else {
      savedTheme = nil
      theme = ServerTheme()
      return cache.keep(nil)
    }
    let count = themeCount
    Task {
      do { try await loadTheme(url, count) } catch { log.error("No new theme: \(error, privacy: .public)") }
    }
  }

  /// If anything is wrong with the answer, the last theme stays.
  private func loadTheme(_ url: URL, _ count: Int) async throws {
    let etag = savedTheme?.url == url ? savedTheme?.etag : nil
    let (data, response) = try await send("GET", url, kind: "theme", etag: etag)
    // Another shell may have come in the meantime, for another user.
    guard count == themeCount, response.statusCode != 304 else { return }
    guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
    guard try document(data, response).tag == "theme" else {
      throw unusable(response, Element.ParseError(message: "\(url) did not answer with a <theme>."))
    }
    let new = SavedTheme(url: url, etag: response.value(forHTTPHeaderField: "ETag"), markup: data)
    show(new)
    cache.keep(new)
  }

  private func show(_ saved: SavedTheme) {
    guard let root = try? Element.parse(saved.markup), root.tag == "theme" else { return }
    savedTheme = saved
    let new = ServerTheme(root)
    if new != theme { theme = new }
  }

  // MARK: Links

  /// Opens a link from outside the app. False if it leads to another server.
  @discardableResult
  func open(link text: String) async -> Bool {
    guard let url = address(text) else {
      log.error("Not a link to this server: \(text, privacy: .public)")
      return false
    }
    // If there is nothing yet, it opens with the shell.
    if baseLayers.isEmpty {
      link = (url, false)
      return true
    }
    let place = place(of: url)
    let closing = place?.isRoot == true ? place?.layer.stack.flatMap(\.screens).dropFirst() ?? [] : []
    await askToLeave(Array(closing)) {
      self.link = (url, false)
      self.follow(url)
      // Also if it was there already, since something may have happened to it.
      if self.link != nil { self.visibleScreen?.isStale = true }
    }.value
    return true
  }

  /// An address on this server, written as the app's own are. Nil for any other, however much it looks like one.
  private func address(_ text: String) -> URL? { URL(string: text, relativeTo: home).flatMap { address($0.absoluteURL) } }

  private func address(_ url: URL) -> URL? {
    guard url.hasSameOrigin(as: home), url.user() == nil, url.password() == nil,
      var parts = URLComponents(url: home, resolvingAgainstBaseURL: true)
    else { return nil }
    parts.percentEncodedPath = url.path().isEmpty ? "/" : url.path()
    parts.percentEncodedQuery = url.query()
    parts.fragment = nil
    return parts.url
  }

  /// Shows the screen at an address: in the tab that starts there, or on top of the closest one.
  private func follow(_ url: URL) {
    guard let (tab, layer, isRoot) = place(of: url) else {
      link = nil
      return
    }
    if let tab { selectedTab = tab.id }
    if isRoot {
      layer.path = []
      layer.presented = nil
    } else if !layer.top.visibleScreen.url.hasSameScreen(as: url) {
      let screen = Screen(url: url)
      screen.isLinked = true
      layer.top.path.append(screen)
    }
  }

  /// Where a link opens, and whether that is the first screen there. Nil for the app itself.
  private func place(of url: URL) -> (tab: AppTab?, layer: Layer, isRoot: Bool)? {
    if url.hasSameScreen(as: home) { return nil }
    func closeness(_ tab: AppTab) -> Int {
      if tab.url.hasSameScreen(as: url) { return .max }
      let folder = tab.url.path().hasSuffix("/") ? tab.url.path() : tab.url.path() + "/"
      return url.path().hasPrefix(folder) ? folder.count : 0
    }
    var tab = tabs.first { $0.id == selectedTab }
    for each in tabs where closeness(each) > tab.map(closeness) ?? 0 { tab = each }
    guard let layer = single ?? tab?.layer else { return nil }
    return (tab, layer, (tab?.url ?? layer.root.url).hasSameScreen(as: url))
  }

  /// Moves a screen that was opened by its address to the tab that the server says it belongs to.
  private func move(_ screen: Screen, to id: String) {
    guard let tab = tabs.first(where: { $0.id == id }), let layer = layer(of: screen), layer.path.contains(screen),
      !tab.layer.stack.contains(where: { $0 === layer })
    else { return }
    let isVisible = screen === visibleScreen
    layer.path.removeAll { $0 === screen }
    tab.layer.top.path.append(screen)
    if isVisible { selectedTab = id }
  }

  // MARK: Copies

  /// Everything the server may have made an answer for. A copy for another is not shown.
  private var reader: String {
    let headers = device().headers(platform: Device.platform, canPush: push != nil, canRemind: reminders != nil).sorted { $0.key < $1.key }
    return ([catalogs] + headers.map(\.value)).joined(separator: "\n")
  }

  /// What the cache has, unless the user it was for has gone.
  private func copy(_ kind: String, _ url: URL) async -> (copy: Copy, data: Data)? {
    cache.keep(for: reader)
    guard cache.contains(kind, url) else { return nil }
    if cache.hasToken, await isTokenGone() {
      forgetUser()
      return nil
    }
    return await cache.find(kind, url)
  }

  /// A token that takes its time is being renewed, so there is a user.
  private func isTokenGone() async -> Bool {
    guard let token else { return true }
    return await withCheckedContinuation { done in
      var isDone = false
      func finish(_ isGone: Bool) {
        if !isDone { done.resume(returning: isGone) }
        isDone = true
      }
      Task {
        do { finish(try await token(false) == nil) } catch { finish(false) }
      }
      Task {
        try? await Task.sleep(for: .seconds(1))
        finish(false)
      }
    }
  }

  /// Answers that mean the server can't do its work now.
  private static let outages: Set<Int> = [500, 502, 503, 504]

  private struct Outage: Error { var cause: (any Error)? }

  private func isOutage(_ error: any Error) -> Bool {
    if let error = error as? URLError { return ![.cancelled, .badServerResponse].contains(error.code) }
    return error is Outage
  }

  private func savesItself(_ input: Element) -> Bool {
    (input.request?.method ?? "GET") != "GET" && input["include"] != "form"
  }

  // MARK: Saving

  private func readSaved() -> SavedApp? { saved.flatMap { try? JSONDecoder().decode(SavedApp.self, from: $0) } }

  /// Where the user is and what they have entered, to pass to `start` later.
  func save() -> Data? {
    // Not restored yet, such as when the server could not be reached.
    if baseLayers.isEmpty { return saved }
    let layers =
      single.map { [SavedApp.Layer($0, tab: nil, input: unsent)] }
      ?? tabs.map { SavedApp.Layer($0.layer, tab: $0.id, input: unsent) }
    return try? JSONEncoder().encode(SavedApp(tab: selectedTab, layers: layers, link: link?.url))
  }

  /// Input the server does not have. Passwords are never saved.
  private func unsent(on screen: Screen) -> [String: String] {
    guard let content = screen.content else { return screen.restoredInput }
    var input: [String: String] = [:]
    for (element, _, key) in fields(in: content) {
      let isSent = savesItself(element)
      let value = value(of: element, on: screen)
      if !isSent, element["kind"] != "password", !["hidden", "file-field"].contains(element.tag), value != screen.loadedInput[key] { input[key] = value }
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
    screen.isLinked = old.isLinked ?? false
    return screen
  }

  /// Loads the visible screen if it never was, or if a change made it out of date.
  /// Runs after everything that can reveal a screen.
  private func settle() async {
    tellShown()
    guard let screen = visibleScreen else { return }
    if screen.phase == .idle || screen.isStale { await load(screen) }
  }

  /// Pass how long the app was in the background. After a while, other people and devices have
  /// changed things that no response told this app about.
  func comeBack(after time: Duration) async {
    // The user may have been in the settings.
    refreshPush()
    if time >= .seconds(60) {
      changeCount += 1
      expiry = changeCount
      for screen in liveScreens { screen.isStale = true }
    } else if visibleScreen?.outdatedSince == nil {
      return
    }
    await settle()
  }

  /// Fetches a screen, keeping what it shows and what the user has typed meanwhile.
  func load(_ screen: Screen) async {
    screen.latestLoad += 1
    let load = screen.latestLoad
    var start = changeCount
    if screen.content == nil { screen.phase = .loading }
    let isLink = link?.url.hasSameScreen(as: screen.url) == true

    // A copy is only for a screen with nothing to show. For others, its ETag may save a download.
    let found = await copy("screen", screen.url)
    guard load == screen.latestLoad else { return }
    if screen.content == nil, let found, let use = found.copy.use(at: cache.now()), use != .onError,
      show(found, on: screen), use == .fresh
    {
      if isLink { link = nil }
      return await finish(screen)
    }
    let cover = Task {
      try await Task.sleep(for: patience)
      if load == screen.latestLoad, screen.content == nil { showOutdated(found, on: screen) }
    }
    defer { cover.cancel() }

    do {
      start = changeCount
      let since = cache.clock
      let (data, response) = try await send("GET", screen.url, kind: "screen", etag: found?.copy.etag)
      guard load == screen.latestLoad else { return }
      if isLink, response.statusCode != 401, !Self.outages.contains(response.statusCode) { link = nil }
      if response.statusCode == 304, let found {
        let copy = cache.confirm(found.copy, response, since: since)
        let origin = Screen.Origin(groups: copy.groups, madeAt: copy.madeAt, etag: copy.etag, status: 200)
        // What is on screen may be exactly this. Drawing it again would start everything in it anew.
        if screen.content != nil, screen.origin.etag == copy.etag, screen.isUntouched, screen.drafts.isEmpty {
          arrived(on: screen, from: origin, asOf: start)
        } else {
          show(try Element.parse(found.data), on: screen, from: origin, asOf: start, isLoad: true)
        }
        screen.url = response.url ?? screen.url
        return await finish(screen)
      }
      if Self.outages.contains(response.statusCode),
        screen.content != nil || found?.copy.canCover(at: cache.now()) == true
      {
        throw Outage()
      }
      let root = try document(data, response)
      let isRefused = isLink && root.tag == "app" && response.statusCode == 401
      if isRefused { link = (screen.url, true) }
      if root.tag == "app", isRefused || !isReplaced {
        // An older screen may still be loading when the user has already signed in again.
        if layer(of: screen) != nil { await replace(shell: root, response: response) }
        return
      }
      guard root.tag == "screen" else {
        throw unusable(response, Element.ParseError(message: "\(screen.url) answered with <\(root.tag)>, not a <screen>."))
      }
      if response.statusCode >= 400 {
        cache.delete("screen", screen.url)
        if screen.origin.isCopy { screen.content = nil }
        if screen.content != nil { throw URLError(.badServerResponse) }
      }
      if response.statusCode == 200 {
        cache.store("screen", asked: screen.url, response, data, since: since, withToken: sentToken)
      }
      screen.url = response.url ?? screen.url
      show(root, on: screen, from: origin(response), asOf: start, isLoad: true)
      await finish(screen)
    } catch {
      guard load == screen.latestLoad else { return }
      let message = describe(error)
      if isOutage(error) {
        if screen.content != nil {
          screen.outdatedSince = screen.origin.madeAt
          screen.isStale = true
          return
        }
        if showOutdated(found, on: screen) { return }
      } else if screen.origin.isCopy {
        cache.delete("screen", screen.url)
        screen.content = nil
      }
      if screen.content != nil {
        log.error("\(message, privacy: .public)")
      } else {
        screen.phase = .failed(message)
      }
    }
  }

  /// What comes after a screen has loaded.
  private func finish(_ screen: Screen) async {
    // Something changed on the way here.
    if screen.isStale, screen === visibleScreen { return await load(screen) }
    // The screen lists everything, but the user is still searching.
    if let search = screen.content?.first(where: { $0.tag == "search" }), screen.drafts[search.uid]?.isEmpty == false {
      await perform(search, on: screen, replacesEarlier: true, isAutomatic: true)
    }
  }

  /// False if the copy can't be read.
  private func show(_ found: (copy: Copy, data: Data), on screen: Screen) -> Bool {
    guard let root = try? Element.parse(found.data), root.tag == "screen" else { return false }
    let origin = Screen.Origin(groups: found.copy.groups, madeAt: found.copy.madeAt, etag: found.copy.etag, isCopy: true)
    show(root, on: screen, from: origin, asOf: changeCount, isLoad: true)
    return true
  }

  /// Shows a copy because the server can't be reached. False if there is none for that.
  @discardableResult
  private func showOutdated(_ found: (copy: Copy, data: Data)?, on screen: Screen) -> Bool {
    guard let found, found.copy.canCover(at: cache.now()), show(found, on: screen) else { return false }
    screen.outdatedSince = found.copy.madeAt
    screen.isStale = true
    return true
  }

  private func origin(_ response: HTTPURLResponse) -> Screen.Origin {
    Screen.Origin(
      groups: response.quotedList("Cache-Groups"), madeAt: cache.now(), etag: response.value(forHTTPHeaderField: "ETag"),
      status: response.statusCode)
  }

  /// `start` is the `changeCount` when the request was sent.
  private func arrived(on screen: Screen, from origin: Screen.Origin, asOf start: Int) {
    screen.origin = origin
    screen.outdatedSince = nil
    screen.isStale = expiry > start || origin.groups.contains { changedGroups[$0, default: 0] > start }
  }

  /// `isLoad` keeps what the user has typed.
  private func show(
    _ root: Element, on screen: Screen, from origin: Screen.Origin, asOf start: Int, isLoad: Bool
  ) {
    if isLoad, screen.isLinked, screen.content == nil, let tab = root["tab"] { move(screen, to: tab) }
    var drafts: [Int: String] = [:]
    var files: [String: PickedFile] = [:]
    if isLoad, let old = screen.content {
      let typed = fields(in: old).compactMap { field -> (String, String)? in
        // An input that saves itself has nothing to keep once the server has answered.
        let isSaved = savesItself(field.element) && changes[field.element.uid] == nil
        return isSaved ? nil : screen.drafts[field.element.uid].map { (field.key, $0) }
      }
      let byKey = Dictionary(typed, uniquingKeysWith: { first, _ in first })
      for field in fields(in: root) { drafts[field.element.uid] = byKey[field.key] }
      files = self.files(on: screen).filter { byKey[$0.key] != nil }
    }
    if screen.content == nil {
      for field in fields(in: root) { drafts[field.element.uid] = screen.restoredInput[field.key] }
      screen.edited = Set(screen.restoredInput.keys)
      screen.restoredInput = [:]
    }
    screen.drafts = drafts
    screen.content = root
    track(screen)
    keep(files, on: screen)
    screen.isUntouched = true
    screen.phase = .loaded
    if isLoad {
      screen.savedInput = [:]
      screen.loadedInput = Dictionary(
        fields(in: root).map { ($0.key, initialValue(of: $0.element)) }, uniquingKeysWith: { _, last in last })
    }
    arrived(on: screen, from: origin, asOf: start)
    if isLoad { tellShown() }
  }

  // MARK: What the user does

  /// Runs a control, asking its question first.
  func tap(_ element: Element, on screen: Screen) async {
    if isDisabled(element, on: screen) { return }
    let control = guarded(element, on: screen)
    if control.question != nil, !isPreview {
      under(screen).confirming = control
    } else {
      await perform(element, on: screen)
    }
  }

  /// Whether an element is off now, which an update may have changed since it was drawn.
  func isDisabled(_ element: Element, on screen: Screen) -> Bool {
    (screen.content?.first { $0.uid == element.uid } ?? element).isDisabled
  }

  /// Stores what the user entered, and runs the input's control if it has one.
  func enter(_ value: String, into element: Element, on screen: Screen, delay: Duration = .zero) {
    guard screen.drafts[element.uid] != value, !isDisabled(element, on: screen) else { return }
    if let key = key(of: element, on: screen) { screen.edited.insert(key) }
    screen.drafts[element.uid] = value
    if element.request != nil, element.trigger == nil || element.trigger == .change {
      schedule(element, on: screen, delay: delay)
    }
    if let form = form("", around: element, in: screen), form.request != nil, form.trigger == .change {
      schedule(form, on: screen, delay: delay)
    }
  }

  /// Runs an input's or a form's control after a change, unless another one follows within `delay`.
  private func schedule(_ element: Element, on screen: Screen, delay: Duration) {
    let key = key(of: element, on: screen)
    changes[element.uid]?.cancel()
    changes[element.uid] = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      // The new one may have been changed too, and then has a task of its own.
      if let current = current(element, key: key, on: screen), current.uid == element.uid || changes[current.uid] == nil {
        await perform(current, on: screen, replacesEarlier: true)
      }
      if !Task.isCancelled { changes[element.uid] = nil }
    }
  }

  private func key(of element: Element, on screen: Screen) -> String? {
    if element.tag == "form" { return element.id ?? "form" }
    return screen.content.flatMap { fields(in: $0).first { $0.element.uid == element.uid }?.key }
  }

  /// What stands for an element now, if it sends a form that an answer has replaced meanwhile.
  private func current(_ element: Element, key: String?, on screen: Screen) -> Element? {
    let isForm = element.tag == "form"
    guard isForm || element["include"] == "form" else { return element }
    guard let content = screen.content else { return nil }
    if let same = content.first(where: { $0.uid == element.uid }) { return same }
    if isForm { return content.first { $0.tag == "form" && ($0.id ?? "form") == key } }
    return fields(in: content).first { $0.key == key }?.element
  }

  /// Stores a suggestion that the user chose, and runs its control if it has one.
  func choose(_ option: Option, for element: Element, on screen: Screen) {
    if isDisabled(element, on: screen) { return }
    if let older = choices.removeValue(forKey: element.uid) { changes.removeValue(forKey: older)?.cancel() }
    fillIn(option.value, into: element, on: screen)
    guard let control = element.control(of: option) else { return }
    choices[element.uid] = control.uid
    schedule(control, on: screen, delay: .zero)
  }

  /// Stores a suggestion. That is no reason to ask for more of them.
  private func fillIn(_ value: String, into element: Element, on screen: Screen) {
    guard element.fetchesSuggestions else { return enter(value, into: element, on: screen) }
    changes.removeValue(forKey: element.uid)?.cancel()
    if let key = key(of: element, on: screen) { screen.edited.insert(key) }
    screen.drafts[element.uid] = value
    if let form = form("", around: element, in: screen), form.request != nil, form.trigger == .change {
      schedule(form, on: screen, delay: .zero)
    }
  }

  func appear(_ element: Element, on screen: Screen) async {
    // It counts once it is no longer disabled.
    guard !isDisabled(element, on: screen), screen.appeared.insert(element.uid).inserted else { return }
    await perform(element, on: screen)
  }

  /// One round of `trigger="every 5s"`.
  func poll(_ element: Element, on screen: Screen) async {
    if under(screen) === visibleScreen { await perform(element, on: screen) }
  }

  // MARK: Controls that wait for their time

  private func track(_ screen: Screen) {
    let timers = screen.timers.tracking(screen.content, at: cache.now(), known: components)
    if timers != screen.timers { screen.timers = timers }
  }

  /// How many seconds until something on a screen is due. Nil if nothing is, or if the user doesn't see the screen.
  func untilDue(on screen: Screen) -> Double? {
    screen === visibleScreen ? screen.timers.untilDue(at: cache.now()) : nil
  }

  /// Runs what is due on a screen.
  func runDue(on screen: Screen) async {
    guard screen === visibleScreen else { return }
    let due = screen.timers.takeDue(at: cache.now()).compactMap { uid in screen.content?.first { $0.uid == uid } }
    await withTaskGroup { group in
      for element in due { group.addTask { await self.perform(element, on: screen, isAutomatic: true) } }
    }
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
    let closing = layer.path.filter { !path.contains($0) }
    if guardQuestion(closing: closing) != nil { layer.refusals += 1 }
    return askToLeave(closing) { layer.path = path }
  }

  /// Goes back from a screen on top of a stack.
  func pop(_ screen: Screen) {
    guard let layer = layer(of: screen), let index = layer.path.firstIndex(of: screen) else { return }
    setPath(Array(layer.path[..<index]), of: layer)
  }

  /// For the button that a sheet on the Mac gets.
  @discardableResult
  func closeSheet(with screen: Screen) -> Task<Void, Never>? { layer(of: screen)?.parent.map(dismiss) }

  func isInSheet(_ screen: Screen) -> Bool { layer(of: screen)?.style == .sheet }

  /// For native gestures: swiping a sheet down.
  @discardableResult
  func dismiss(over layer: Layer) -> Task<Void, Never> {
    askToLeave(layer.presented?.stack.flatMap(\.screens) ?? []) { layer.presented = nil }
  }

  // MARK: Unsaved changes

  /// The question of a form with changes that would be lost with these screens.
  func guardQuestion(closing screens: [Screen]) -> String? {
    for screen in screens.reversed() {
      let form = screen.content?.first { each in
        each.tag == "form" && each["guard"]?.isEmpty == false && fields(in: each).contains { element, _, key in
          screen.edited.contains(key) && !savesItself(element)
            && value(of: element, on: screen) != screen.savedInput[key] ?? screen.loadedInput[key] ?? initialValue(of: element)
        }
      }
      if let form { return form["guard"] }
    }
    return nil
  }

  /// A control with a `guard` asks what the forms that it may close ask, unless it has a question of its own.
  private func guarded(_ element: Element, on screen: Screen) -> Element {
    guard let scope = element.guardScope, element.question == nil,
      let question = guardQuestion(closing: [under(screen)] + closed(by: scope, from: screen))
    else { return element }
    var control = element
    control.attributes.merge(["confirm": question, "confirm-label": "Discard", "role": "destructive"]) { $1 }
    return control
  }

  /// Closes screens for the user, who is asked first if that loses anything.
  @discardableResult
  private func askToLeave(_ closing: [Screen], go: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    if let question = guardQuestion(closing: closing), let screen = visibleScreen,
      var button = try? Element.parse(Data("<button label=\"Discard\" role=\"destructive\"/>".utf8))
    {
      button.attributes["confirm"] = question
      screen.leaving = (button.uid, go)
      guard screen.confirming != nil else {
        screen.confirming = button
        return Task {}
      }
      // One that SwiftUI never showed. It shows another only after there was none.
      screen.confirming = nil
      return Task {
        try? await Task.sleep(for: .milliseconds(50))
        if screen.leaving?.uid == button.uid { screen.confirming = button }
      }
    }
    go()
    return Task { await settle() }
  }

  /// A form that was sent has nothing left to lose, except what the user changed since.
  private func markSaved(_ form: Element, sent: [String: String], on screen: Screen) {
    for (element, _, key) in fields(in: form) {
      let value = value(of: element, on: screen)
      guard value == sent[key] else { continue }
      screen.edited.remove(key)
      screen.savedInput[key] = value
    }
  }

  // MARK: Running a control

  /// `isAutomatic` when it was not the user who did it.
  func perform(
    _ element: Element, on screen: Screen, replacesEarlier: Bool = false, isAutomatic: Bool? = nil
  ) async {
    // Its question was on the visible screen.
    let isBeside = accessory?.content?.first { $0.uid == element.uid } != nil
    let screen = isBeside ? accessory ?? screen : screen
    if let leaving = screen.leaving, leaving.uid == element.uid {
      screen.leaving = nil
      leaving.go()
      return await settle()
    }
    if isDisabled(element, on: screen) { return }
    let isAutomatic = isAutomatic ?? element.trigger?.isAutomatic ?? false
    func tellUsed(_ control: Element) {
      if !isAutomatic { self.tellUsed(element, control: control, on: screen) }
    }
    if let scope = element.close {
      // Someone who has just answered its own question is not asked another.
      let closing = element.question == nil ? closed(by: scope, from: screen) : []
      return await askToLeave(closing) {
        tellUsed(element)
        self.close(scope, from: screen)
      }.value
    }
    if element.isShared || element.copy != nil || element.asksForPush { tellUsed(element) }
    if element.isShared {
      let shared = Shared(element, from: screen.url)
      if let address = element["share-url"], shared?.url == nil {
        log.error("Not an address to share: \(address, privacy: .public)")
      }
      if let shared { share(shared) }
      return
    }
    if let text = element.copy {
      copy(text)
      return say(Message("Copied"))
    }
    if element.asksForPush { return await askForPush(from: element, on: screen) }

    var control = element
    /// What has the values.
    var source = element
    if let id = element["submit"] {
      guard let form = form(id, around: element, in: screen) else {
        log.error("No form to submit: \(id, privacy: .public)")
        return
      }
      if form.isDisabled { return }
      // Sending a form makes the request for its last change pointless.
      changes.removeValue(forKey: form.uid)?.cancel()
      source = form
      if element.request == nil { control = form }
    } else if element["include"] == "form" {
      source = form("", around: element, in: screen) ?? element
    }
    guard let (method, address) = control.request else { return }

    if control.isSignIn || control.open == .browser { tellUsed(control) }
    if control.isSignIn {
      return startSignIn(at: address, callback: control["callback"], from: screen.url, on: screen)
    }
    if control.open == .browser { return await leave(for: address, from: screen.url) }
    guard var url = resolve(address, from: screen.url) else {
      log.error("Not on this server: \(address, privacy: .public)")
      return
    }

    // While a form is filled in, the names of its files are enough.
    let withFiles = method == "GET" || (replacesEarlier && source.tag == "form")
      ? [] : sentFields(in: source).filter { $0.element.tag == "file-field" }
    if let task = withFiles.lazy.compactMap({ screen.shrinking[$0.key] }).first {
      if await task.value { await perform(element, on: screen, replacesEarlier: replacesEarlier, isAutomatic: isAutomatic) }
      return
    }
    let values = submitted(by: source, on: screen)
    if method == "GET", !values.isEmpty {
      url = url.adding(query: FormEncoding.encode(values))
    }

    let opensScreen = method == "GET" && (control.open != nil || (control["target"] == nil && control.tag != "option"))
    let reminds = element["remind"] != nil
    if element.asksForLocation || reminds, opensScreen || !element.isRunByHand {
      log.error("Only a control that the user runs, and that opens no screen with its request, can have `ask` or `remind`.")
      return
    }
    if opensScreen {
      // A second tap while the first is still animating.
      guard under(screen) === visibleScreen else { return }
      tellUsed(control)
      await open(url, as: control.open ?? .push, from: screen, title: element["loading-title"])
      return
    }

    // One that selects itself is never busy, so that the last of several taps counts.
    let guess = element.selectsItself && !replacesEarlier
      ? screen.guesses.start(screen.content?.first { $0.uid == element.uid } ?? element) : nil
    if guess == nil {
      if !replacesEarlier, screen.busy.contains(element.uid) { return }
      screen.busy.insert(element.uid)
    }
    tellUsed(control)
    defer {
      if let guess { screen.guesses.end(guess) } else { screen.busy.remove(element.uid) }
      for field in withFiles { screen.progress[field.element.uid] = nil }
    }
    let shell = shellVersion
    // The server gets one change after the other, so that it ends with the last too.
    if method != "GET" { await guess?.turn() }
    let start = changeCount
    let sent = entered(on: screen)
    do {
      var headers: [String: String] = [:]
      if element.asksForLocation {
        let isPrecise = element.asksForPreciseLocation
        headers["Hyper-Location"] = await locate(isPrecise).header(isPrecise: isPrecise)
      }
      let reminder = reminds ? Reminder(element, from: screen.url, now: cache.now()) : nil
      if reminds {
        let permission = reminder == nil ? nil : await reminders?.allow()
        headers["Hyper-Reminder"] = (permission ?? .unavailable).rawValue
      }
      // Closed while the system was asking.
      if !headers.isEmpty, Task.isCancelled || layer(of: screen) == nil { return }
      var body = method == "GET" ? nil : RequestBody.form(values)
      var files: [PickedFile] = []
      if !withFiles.isEmpty {
        var parts = parts(of: source, on: screen)
        files = parts.compactMap(\.file)
        if parts.contains(where: { $0.upload != nil }) {
          if let (data, response) = try await upload(&parts, for: element, on: screen) {
            try Task.checkCancellation()
            return try await apply(data, response, method: method, sentAt: start, from: control, on: screen, sent: nil)
          }
          try Task.checkCancellation()
          // Closed while the files were on their way.
          if layer(of: screen) == nil { return }
        }
        if withFiles.allSatisfy({ $0.element["upload"] != nil }) {
          body = .form(parts.map { ($0.name, $0.text ?? "") })
        } else {
          body = try await .multipart(parts)
          body?.onProgress = reporter(parts.filter { $0.text == nil }.map(\.uid), for: element, on: screen)
        }
      }
      let (data, response) = try await send(method, url, kind: "fragment", body: body, headers: headers)
      if method != "GET", response.statusCode < 400 {
        cache.invalidate(response.quotedList("Cache-Group-Invalidation"), url)
      }
      if response.statusCode < 400 { for file in files { references[file.url] = nil } }
      // Not for someone who has signed out meanwhile.
      if response.statusCode < 400, shell == shellVersion {
        if let reminder, headers["Hyper-Reminder"] == "granted" { await reminders?.set(reminder) }
        if let id = element["forget"] { reminders?.remove(id) }
      }
      if element["submit"] != nil, method != "GET", response.statusCode < 400 { markSaved(source, sent: sent, on: screen) }
      try Task.checkCancellation()
      if let guess {
        guard screen.guesses.counts(guess, isSuccess: response.statusCode < 400) else { return }
        if response.statusCode < 400, var content = screen.content {
          screen.guesses.confirm(guess, in: &content)
          screen.content = content
          screen.isUntouched = false
        }
        screen.guesses.end(guess)
      }
      try await apply(
        data, response, method: method, sentAt: start, from: control, on: screen, sent: replacesEarlier ? sent : nil)
      if response.value(forHTTPHeaderField: "Hyper-Ask") == "push", let screen = visibleScreen {
        await askForPush(from: try Element.parse(Data("<button/>".utf8)), on: screen)
      }
    } catch is CancellationError {
    } catch let error as URLError where error.code == .cancelled {
    } catch {
      // A failed poll will try again by itself, and suggestions only help.
      if case .every = control.trigger { return }
      if control.fetchesSuggestions { return }
      if let guess, !screen.guesses.counts(guess, isSuccess: false) { return }
      under(screen).errorMessage = describe(error)
    }
  }

  // MARK: Notifications

  /// Gives the server the token, if it is another one than it has. Never asks the user.
  func refreshPush() {
    guard push != nil, pushURL != nil else { return }
    Task {
      do { _ = try await register(mayAsk: false) } catch { log.error("\(error, privacy: .public)") }
    }
  }

  private func askForPush(from element: Element, on screen: Screen) async {
    guard screen.busy.insert(element.uid).inserted else { return }
    defer { screen.busy.remove(element.uid) }
    let start = changeCount
    do {
      guard let (data, response) = try await register(mayAsk: true) else { return }
      try await apply(data, response, method: "POST", sentAt: start, from: element, on: screen, sent: nil)
    } catch is CancellationError {
    } catch {
      under(screen).errorMessage = describe(error)
    }
  }

  /// Nil if there was nothing to tell the server.
  private func register(mayAsk: Bool) async throws -> (Data, HTTPURLResponse)? {
    guard let push, let url = pushURL else {
      log.error("Notifications need a push function, and an <app push>.")
      return nil
    }
    let shell = shellVersion
    let token = try await push(mayAsk)
    // Someone has signed in or out meanwhile.
    guard shell == shellVersion, url == pushURL else {
      refreshPush()
      return nil
    }
    let old = pushToken
    if !mayAsk, token == old { return nil }
    pushToken = token
    var isDone = false
    // If not, it is sent again next time.
    defer { if !isDone, shell == shellVersion, url == pushURL { pushToken = old } }
    let known = (token ?? old).map { [(name: "token", value: $0)] } ?? []
    let body = RequestBody.form(known + [(name: "permission", value: token == nil ? "denied" : "granted")])
    let (data, response) = try await send("POST", url, kind: "fragment", body: body)
    isDone = response.statusCode < 400
    if isDone { cache.invalidate(response.quotedList("Cache-Group-Invalidation"), url) }
    return (data, response)
  }

  /// `sent` is what the inputs held, if a change sent the request.
  private func apply(
    _ data: Data, _ response: HTTPURLResponse, method: String, sentAt start: Int, from control: Element,
    on screen: Screen, sent: [String: String]?
  ) async throws {
    var updates: [Element] = []
    var content: [Element] = []
    var newScreen: Element?
    let message = Message(header: response.value(forHTTPHeaderField: "Nav-Message"))
    var isNothing = false
    let files = response.statusCode < 400 && sent == nil ? [:] : files(on: screen)
    if let signal = Signal(response) { self.signal(signal) }

    if response.statusCode == 413, !response.isMarkup { throw TooLarge() }
    if data.isEmpty {
      guard response.statusCode < 400 || response.navigates else { throw URLError(.badServerResponse) }
    } else {
      let root = try document(data, response)
      switch root.tag {
      case "app":
        if response.statusCode != 401 || layer(of: screen) != nil {
          say(message)
          await replace(shell: root, response: response)
        }
        return
      case "screen": newScreen = root
      case "response":
        flatten(root, updates: &updates, content: &content)
        isNothing = root.children.isEmpty
      case "update": updates = [root]
      default: content = [root]
      }
    }

    let typed = sent.map { self.typed(since: $0, on: screen) }

    // 1. The control's own target, then out-of-band updates.
    let style = control["swap"].flatMap(SwapStyle.init) ?? .outer
    let succeeded = response.statusCode < 400
    let empties = succeeded && (style == .delete || (style == .inner && method == "GET" && isNothing))
    if !content.isEmpty || empties,
      let target = control["target"].flatMap({ Target($0, on: control) })
    {
      if screen.content?.swap(target, style, with: content) == true {
        screen.isUntouched = false
      } else {
        log.error("No target \(control["target"] ?? "", privacy: .public) on \(screen.url, privacy: .public)")
      }
    }
    for update in updates { applyEverywhere(update, except: typed?.newer ?? []) }
    for each in Set(liveScreens).union([screen]) { track(each) }

    var start = start
    if succeeded, method != "GET" {
      let groups = response.quotedList("Cache-Group-Invalidation")
      changeCount += 1
      for group in groups { changedGroups[group] = changeCount }
      // What it brings along already has the change.
      start = changeCount
      for live in liveScreens where !live.origin.groups.isDisjoint(with: groups) { live.isStale = true }
    }

    // 2. A whole screen.
    if let newScreen {
      if let style = control.open, let destination = place(style, from: screen, url: response.url ?? screen.url) {
        show(newScreen, on: destination, from: Screen.Origin(groups: response.quotedList("Cache-Groups"), madeAt: cache.now(), status: response.statusCode), asOf: start, isLoad: false)
      } else {
        show(newScreen, on: under(screen), from: Screen.Origin(groups: response.quotedList("Cache-Groups"), madeAt: cache.now(), status: response.statusCode), asOf: start, isLoad: false)
      }
    }

    if let typed { keep(typed, on: screen) }
    keep(files, on: screen)

    // 3. The message, and navigation: close, tab, open.
    say(message)
    if let scope = response.value(forHTTPHeaderField: "Nav-Close").flatMap(CloseScope.init) {
      close(scope, from: screen)
    }
    if let tab = response.value(forHTTPHeaderField: "Nav-Tab"), tabs.contains(where: { $0.id == tab }) {
      selectedTab = tab
    }
    if let parts = response.value(forHTTPHeaderField: "Nav-Open")?.split(separator: " ", maxSplits: 2),
      parts.count == 3, parts[0] == "auth"
    {
      startSignIn(at: String(parts[2]), callback: String(parts[1]), from: response.url ?? screen.url, on: screen)
    }
    if let parts = response.value(forHTTPHeaderField: "Nav-Open")?.split(separator: " ", maxSplits: 1),
      parts.count == 2, let style = OpenStyle(rawValue: String(parts[0]))
    {
      let (address, base) = (String(parts[1]), response.url ?? screen.url)
      if style == .browser {
        await leave(for: address, from: base)
      } else if let url = resolve(address, from: base), let from = visibleScreen {
        await open(url, as: style, from: from, title: nil)
      }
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

  /// `newer` are the inputs that the user has changed since the request. They keep that.
  private func applyEverywhere(_ update: Element, except newer: Set<Int>) {
    let setsValue = update.children.isEmpty && update["swap"] == nil && update["value"] != nil
    let input = setsValue ? update["target"].flatMap { Target($0, on: update) } : nil
    for screen in liveScreens + [accessory].compactMap({ $0 }) {
      if let input = input.flatMap({ target in screen.content?.first(where: target.matches) }),
        input.tag != "file-field", !newer.contains(input.uid)
      {
        screen.drafts[input.uid] = nil
      }
      if screen.content?.apply(update: update) == true { screen.isUntouched = false }
    }
    guard let target = update["target"], target.hasPrefix("#tab-") else { return }
    for tab in tabs where "#tab-\(tab.id)" == target {
      for (name, value) in update.attributes where name != "target" {
        tab.element.attributes[name] = value.isEmpty ? nil : value
      }
    }
  }

  // MARK: Signing in

  private func startSignIn(at address: String, callback: String?, from base: URL, on screen: Screen) {
    let page = URL(string: address, relativeTo: base)?.absoluteURL
    guard let page, let started = SignIn(page: page, callback: callback.flatMap { resolve($0, from: base) }) else {
      log.error("Signing in needs a web address with a state, and a callback on this server: \(address)")
      return
    }
    latestSignIn += 1
    let number = latestSignIn
    // On its own, since it can take minutes.
    Task {
      let result = await signIn(page)
      if number == latestSignIn { await finish(started, with: result, on: screen) }
    }
  }

  private func finish(_ started: SignIn, with result: SignIn.Result, on screen: Screen) async {
    if case .failed = result { return say(Message("Couldn't open the page to sign in.", tone: .danger)) }
    guard let url = started.answer(to: result) else {
      // Someone else's link, which could sign this user in to their account.
      return say(Message("Signing in didn't work. Please try again.", tone: .danger))
    }
    guard let screen = layer(of: screen) == nil ? visibleScreen : under(screen) else { return }
    let start = changeCount
    do {
      let (data, response) = try await send("GET", url, kind: "fragment")
      if response.statusCode < 400 { cache.invalidate(response.quotedList("Cache-Group-Invalidation"), url) }
      // A GET only because the way back is one. It changes things like a form.
      try await apply(data, response, method: "POST", sentAt: start, from: Element(tag: "sign-in", attributes: [:], children: [], text: "", uid: 0), on: screen, sent: nil)
    } catch {
      // Nobody waits for the answer to that.
      if case .cancelled = result { return }
      screen.errorMessage = describe(error)
    }
  }

  // MARK: Navigation

  private func leave(for address: String, from base: URL) async {
    guard let url = schemes.resolve(address, from: base) else {
      #if DEBUG
        log.error("Not an allowed scheme: \(address, privacy: .public)")
      #endif
      return
    }
    if await !openExternally(url) { say(Message("No app on this device can open this.")) }
  }

  private func open(_ url: URL, as style: OpenStyle, from screen: Screen, title: String?) async {
    if isPreview {
      _ = try? await send("GET", url, kind: "screen")
      return
    }
    guard let destination = place(style, from: screen, url: url, title: title) else { return }
    await load(destination)
  }

  /// Makes room for a screen that opens from another one. Nil if that one has closed.
  private func place(_ style: OpenStyle, from screen: Screen, url: URL, title: String? = nil) -> Screen? {
    let screen = under(screen)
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
      if screen === shown { shown = nil }
      return screen
    case .browser:
      return nil
    }
    return destination
  }

  /// The screens that `close` would close.
  private func closed(by scope: CloseScope, from screen: Screen) -> [Screen] {
    let screen = under(screen)
    guard let layer = layer(of: screen) else { return [] }
    if scope == .root {
      let base = baseLayers.first { $0.stack.contains { $0 === layer } }
      return Array((base?.stack ?? []).flatMap(\.screens).dropFirst())
    }
    let all = layer.stack.flatMap(\.screens)
    if scope == .screen, let index = layer.path.firstIndex(of: screen) { return Array(all[(index + 1)...]) }
    return layer.parent == nil ? [] : all
  }

  private func close(_ scope: CloseScope, from screen: Screen) {
    let screen = under(screen)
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
      if let parent = layer.parent {
        parent.presented = nil
      } else if let index = layer.path.firstIndex(of: screen),
        let linked = layer.path[...index].firstIndex(where: \.isLinked)
      {
        // The address of a sheet opens as a screen, and has to close as one.
        layer.path.removeSubrange(linked...)
      }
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
    element.normalized(screen.drafts[element.uid] ?? initialValue(of: element))
  }

  func initialValue(of element: Element) -> String {
    element.normalized(element["value"] ?? inputs[element.tag]?(element) ?? "")
  }

  /// Every input, with a key that is the same after the server sends the form again.
  func fields(in root: Element, form: String = "") -> [(element: Element, name: String, key: String)] {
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

  /// Those with a value to send. As in HTML, a disabled input has none.
  func sentFields(in root: Element) -> [(element: Element, name: String, key: String)] {
    fields(in: root).filter { !$0.element.isDisabled }
  }

  private func entered(on screen: Screen) -> [String: String] {
    let inputs = screen.content.map { fields(in: $0) } ?? []
    return Dictionary(inputs.map { ($0.key, value(of: $0.element, on: screen)) }, uniquingKeysWith: { _, last in last })
  }

  /// Input that an answer must not replace.
  private struct Typed {
    /// The inputs from before the answer.
    var uids: Set<Int> = []
    var newer: Set<Int> = []
    var values: [String: (value: String, isNewer: Bool)] = [:]
  }

  /// What is newer than the request, and passwords, which no answer repeats.
  private func typed(since sent: [String: String], on screen: Screen) -> Typed {
    var typed = Typed()
    for (element, _, key) in screen.content.map({ fields(in: $0) }) ?? [] {
      typed.uids.insert(element.uid)
      let value = value(of: element, on: screen)
      let isNewer = value != sent[key]
      if isNewer { typed.newer.insert(element.uid) }
      if isNewer || element["kind"] == "password" { typed.values[key] = (value, isNewer) }
    }
    return typed
  }

  private func keep(_ typed: Typed, on screen: Screen) {
    for (element, _, key) in screen.content.map({ fields(in: $0) }) ?? [] {
      guard let (value, isNewer) = typed.values[key], !typed.uids.contains(element.uid), element.tag != "hidden" else { continue }
      if isNewer || element["value"] == nil { screen.drafts[element.uid] = value }
    }
  }

  private func submitted(by control: Element, on screen: Screen) -> [(name: String, value: String)] {
    sentFields(in: control.tag == "form" ? control : control.withoutChildren)
      .flatMap { $0.element.sent(as: $0.name, value: value(of: $0.element, on: screen)) }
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
  func resolve(_ address: String, from base: URL) -> URL? {
    guard let url = URL(string: address, relativeTo: base)?.absoluteURL,
      url.scheme == home.scheme, url.host() == home.host(), url.port == home.port
    else { return nil }
    return url
  }

  func send(
    _ method: String, _ url: URL, kind: String, body: RequestBody? = nil, etag: String? = nil,
    headers: [String: String] = [:]
  ) async throws -> (Data, HTTPURLResponse) {
    do {
      let (data, response) = try await exchange(method, url, kind: kind, body: body, etag: etag, headers: headers)
      if response.statusCode >= 400 { tell(.failure, url, method: method, status: response.statusCode) }
      return (data, response)
    } catch {
      let isCancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
      if !isCancelled { tell(.failure, url, method: method) }
      throw error
    }
  }

  private func exchange(
    _ method: String, _ url: URL, kind: String, body: RequestBody?, etag: String?, headers: [String: String]
  ) async throws -> (Data, HTTPURLResponse) {
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/vnd.hyper+xml", forHTTPHeaderField: "Accept")
    request.setValue(kind, forHTTPHeaderField: "Hyper-Request")
    request.setValue(Device.platform, forHTTPHeaderField: "Hyper-Platform")
    request.setValue(catalogs, forHTTPHeaderField: "Hyper-Catalogs")
    for (name, value) in device().headers(platform: Device.platform, canPush: push != nil, canRemind: reminders != nil) { request.setValue(value, forHTTPHeaderField: name) }
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    if let body {
      request.setValue(body.type, forHTTPHeaderField: "Content-Type")
      request.httpBody = body.data
    }
    if method != "GET", let pushToken, pushToken.allSatisfy({ $0 > " " && $0 < "\u{7F}" && $0.isASCII }) {
      request.setValue(pushToken, forHTTPHeaderField: "Hyper-Push-Token")
    }
    request.setValue(etag, forHTTPHeaderField: "If-None-Match")
    let token: String?
    do {
      token = try await self.token?(false)
    } catch let error where !(error is CancellationError) {
      // Such as a service that can't be reached to renew it.
      throw Outage(cause: error)
    }
    if token == nil, cache.hasToken { forgetUser() }
    sentToken = token != nil
    request.setValue(token.map { "Bearer \($0)" }, forHTTPHeaderField: "Authorization")
    var (data, response) = try await transport.send(request, onProgress: body?.onProgress)
    if response.statusCode == 401, let new = await newToken(), new != token {
      sentToken = true
      request.setValue("Bearer \(new)", forHTTPHeaderField: "Authorization")
      (data, response) = try await transport.send(request, onProgress: body?.onProgress)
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
  func document(_ data: Data, _ response: HTTPURLResponse) throws -> Element {
    guard response.isMarkup else {
      // A page that isn't from this server, such as a hotel's sign-in page.
      throw unusable(response, response.statusCode < 400 ? Outage() : URLError(.badServerResponse))
    }
    do { return try Element.parse(data) } catch { throw unusable(response, error) }
  }

  private func describe(_ error: any Error) -> String {
    if let cause = (error as? Outage)?.cause { return describe(cause) }
    if error is UploadError { return "The file could not be uploaded. Please try again." }
    if error is TooLarge { return "That is too large to send." }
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

extension HTTPURLResponse {
  fileprivate var isMarkup: Bool { mimeType == "application/vnd.hyper+xml" }
}

extension URL {
  /// For two addresses on the same server.
  fileprivate func hasSameScreen(as other: URL) -> Bool {
    func path(_ url: URL) -> String { url.path().isEmpty ? "/" : url.path() }
    return path(self) == path(other) && query() == other.query()
  }

  func adding(query: String) -> URL {
    guard var parts = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return self }
    parts.percentEncodedQuery = [parts.percentEncodedQuery, query].compactMap { $0 }.joined(separator: "&")
    return parts.url ?? self
  }
}
