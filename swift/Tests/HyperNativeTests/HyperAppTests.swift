import Foundation
import Testing

@testable import HyperNative

/// Answers from a table, and remembers what it was asked.
final class FakeServer: Transport, @unchecked Sendable {
  struct Answer {
    var status = 200
    var headers: [String: String] = [:]
    var xml = ""
  }

  private let lock = NSLock()
  private var answers: [String: Answer] = [:]
  private var log: [String] = []
  private var sent: [String?] = []
  private var interruptions: [String: @MainActor () async -> Void] = [:]
  private var accepted: String??
  private var down = false

  /// Whether nothing gets through.
  var isDown: Bool {
    get { lock.withLock { down } }
    set { lock.withLock { down = newValue } }
  }

  var requests: [String] { lock.withLock { log } }

  /// The `Authorization` header of each request.
  var tokens: [String?] { lock.withLock { sent } }

  /// From now on, anything but this gets a 401 that leads to signing in. Nil is no token at all.
  func accept(_ authorization: String?) { lock.withLock { accepted = .some(authorization) } }

  func on(_ request: String, _ xml: String, status: Int = 200, headers: [String: String] = [:]) {
    lock.withLock { answers[request] = Answer(status: status, headers: headers, xml: xml) }
  }

  /// Runs once, while the answer to a request is on its way.
  func during(_ request: String, _ action: @escaping @MainActor () async -> Void) {
    lock.withLock { interruptions[request] = action }
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let url = request.url!
    let key = "\(request.httpMethod!) \(url.path())\(url.query().map { "?\($0)" } ?? "")"
    let body = request.httpBody.flatMap { $0.isEmpty ? nil : " " + String(decoding: $0, as: UTF8.self) } ?? ""
    if isDown { throw URLError(.cannotConnectToHost) }
    let answer = lock.withLock {
      log.append(key + body)
      let token = request.value(forHTTPHeaderField: "Authorization")
      sent.append(token)
      if let accepted, accepted != token, key != "GET /sign-in" {
        return Answer(status: 401, xml: "<app href=\"/sign-in\"/>")
      }
      let answer = answers[key] ?? Answer(status: 404)
      if let etag = answer.headers["ETag"], etag == request.value(forHTTPHeaderField: "If-None-Match") {
        log[log.count - 1] += " 304"
        return Answer(status: 304, headers: answer.headers)
      }
      return answer
    }
    await lock.withLock { interruptions.removeValue(forKey: key) }?()
    var headers = answer.headers
    if !answer.xml.isEmpty { headers["Content-Type"] = "application/vnd.hyper+xml; charset=utf-8" }
    // Where a redirect led.
    let last = headers["X-URL"].flatMap { URL(string: $0, relativeTo: url)?.absoluteURL } ?? url
    let response = HTTPURLResponse(url: last, statusCode: answer.status, httpVersion: nil, headerFields: headers)!
    return (Data(answer.xml.utf8), response)
  }
}

/// Outlives an app, as files do.
final class MemoryStorage: CacheStorage, @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [String: Data] = [:]

  var files: [String: Data] { lock.withLock { stored } }

  func read(_ file: String) async -> Data? { files[file] }
  func write(_ file: String, _ data: Data) { lock.withLock { stored[file] = data } }
  func delete(_ files: [String]) { lock.withLock { for file in files { stored[file] = nil } } }
  func keepOnly(_ files: Set<String>) { lock.withLock { stored = stored.filter { files.contains($0.key) } } }
}

@MainActor
struct HyperAppTests {
  let server = FakeServer()
  let app: HyperApp

  static func app(
    _ server: FakeServer, token: BearerToken? = nil, cache: ScreenCache? = nil, patience: Duration = .seconds(5)
  ) -> HyperApp {
    HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: ["text-field": { _ in "" }, "toggle": { _ in "false" }, "search": { _ in "" }],
      catalogs: ["core/1"], token: token,
      cache: cache ?? ScreenCache(storage: MemoryStorage()), patience: patience, openExternally: { _ in true })
  }

  init() async {
    app = Self.app(server)
    server.on(
      "GET /",
      """
      <app>
        <tab id="menu" title="Menu" icon="cup" href="/menu"/>
        <tab id="orders" title="Orders" icon="receipt" href="/orders"/>
      </app>
      """)
    server.on(
      "GET /menu",
      """
      <screen title="Menu">
        <toolbar><button id="bag" get="/bag" open="sheet"/></toolbar>
        <item id="latte" get="/latte" open="push" loading-title="Latte"/>
      </screen>
      """, headers: ["Cache-Groups": "\"menu\""])
    server.on(
      "GET /latte",
      """
      <screen title="Caffè latte">
        <button id="bag" get="/bag" open="sheet"/>
        <button id="heart" post="/latte/heart" target="this"/>
      </screen>
      """)
    server.on(
      "GET /bag",
      """
      <screen title="Bag">
        <form id="checkout" post="/orders"><text-field name="name" value=""/></form>
        <button id="done" submit="checkout"/>
        <item id="milk" get="/milk" open="push"/>
      </screen>
      """)
    server.on("GET /milk", "<screen title=\"Milk\"/>")
    server.on("GET /orders", "<screen title=\"Orders\"/>", headers: ["Cache-Groups": "\"orders\""])
    server.on("GET /orders/7", "<screen title=\"Order 7\"/>")
    await app.start()
  }

  func tap(_ id: String) async throws {
    let screen = try #require(app.visibleScreen)
    let element = try #require(screen.content?.first { $0.id == id })
    await app.tap(element, on: screen)
  }

  var titles: [String] { app.tabs[0].layer.stack.flatMap(\.screens).map(\.title) }

  @Test func onlyTheVisibleTabLoads() async {
    #expect(server.requests == ["GET /", "GET /menu"])
    await app.select(tab: "orders").value
    #expect(server.requests.last == "GET /orders")
  }

  @Test func onlyTheFirstOfTwoTabsWithOneIdIsShown() async {
    server.on(
      "GET /",
      """
      <app>
        <tab id="menu" title="Menu" href="/menu"/>
        <tab id="menu" title="Again" href="/orders"/>
        <tab id="orders" title="Orders" href="/orders"/>
      </app>
      """)
    let app = Self.app(server)
    await app.start()
    #expect(app.tabs.map(\.id) == ["menu", "orders"])
    #expect(app.tabs[0].element["title"] == "Menu")
    #expect(app.visibleScreen?.title == "Menu")
  }

  @Test func pushAndSheetAndPushInsideTheSheet() async throws {
    try await tap("latte")
    try await tap("bag")
    try await tap("milk")
    #expect(titles == ["Menu", "Caffè latte", "Bag", "Milk"])
    #expect(app.tabs[0].layer.path.count == 1)
    #expect(app.tabs[0].layer.presented?.path.count == 1)
  }

  @Test func oneResponseClosesTheSheetSwitchesTabAndPushes() async throws {
    server.on(
      "POST /orders",
      """
      <response>
        <update target="#bag" badge=""/>
        <response><update target="#tab-orders" badge="1"/></response>
      </response>
      """,
      headers: ["Nav-Close": "sheet", "Nav-Tab": "orders", "Nav-Open": "push /orders/7"])
    try await tap("bag")
    let sheet = try #require(app.visibleScreen)
    app.enter("Zoë & co", into: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet)
    try await tap("done")

    #expect(server.requests.contains("POST /orders name=Zo%C3%AB%20%26%20co"))
    #expect(titles == ["Menu"])
    #expect(app.selectedTab == "orders")
    #expect(app.visibleScreen?.title == "Order 7")
    #expect(app.tabs[1].element["badge"] == "1")
  }

  @Test func updatesReachEveryLiveScreen() async throws {
    server.on("POST /latte/heart", "<response><button id=\"heart\"/><update target=\"#bag\" badge=\"2\"/></response>")
    try await tap("latte")
    try await tap("heart")
    let screens = app.tabs[0].layer.screens
    #expect(screens.map { $0.content?.first { $0.id == "bag" }?["badge"] } == ["2", "2"])
    #expect(screens[1].content?.first { $0.id == "heart" }?.request == nil)
  }

  @Test func aStaleScreenReloadsWhenTheUserReturnsToIt() async throws {
    server.on("POST /latte/heart", "", status: 204, headers: ["Cache-Group-Invalidation": "\"menu\", \"x\""])
    try await tap("latte")
    try await tap("heart")
    #expect(server.requests.filter { $0 == "GET /menu" }.count == 1)
    await app.setPath([], of: app.tabs[0].layer).value
    #expect(server.requests.filter { $0 == "GET /menu" }.count == 2)
  }

  /// A change to the orders, made on the menu.
  private func changeOrders() async {
    let button = try! Element.parse(Data("<button post=\"/x\"/>".utf8))
    await app.perform(button, on: app.tabs[0].layer.root)
  }

  @Test func aChangeCountsForAScreenThatWasStillLoading() async {
    server.on("POST /x", "", status: 204, headers: ["Cache-Group-Invalidation": "\"orders\""])
    server.during("GET /orders") {
      await app.select(tab: "menu").value
      await changeOrders()
    }
    await app.select(tab: "orders").value
    #expect(server.requests == ["GET /", "GET /menu", "GET /orders", "POST /x"])
    await app.select(tab: "orders").value
    await app.select(tab: "orders").value
    #expect(server.requests.filter { $0 == "GET /orders" }.count == 2)
  }

  @Test func aVisibleScreenLoadsAgainIfItChangedOnTheWay() async {
    server.on("POST /x", "", status: 204, headers: ["Cache-Group-Invalidation": "\"orders\""])
    server.during("GET /orders") { await changeOrders() }
    await app.select(tab: "orders").value
    #expect(server.requests == ["GET /", "GET /menu", "GET /orders", "POST /x", "GET /orders"])
  }

  @Test func comingBackAfterAWhileReloadsWhatTheUserSees() async throws {
    try await tap("latte")
    await app.comeBack(after: .seconds(59))
    #expect(server.requests == ["GET /", "GET /menu", "GET /latte"])
    await app.comeBack(after: .seconds(60))
    #expect(server.requests == ["GET /", "GET /menu", "GET /latte", "GET /latte"])
    await app.setPath([], of: app.tabs[0].layer).value
    await app.setPath([], of: app.tabs[0].layer).value
    #expect(server.requests == ["GET /", "GET /menu", "GET /latte", "GET /latte", "GET /menu"])
  }

  @Test func aFailedFormShowsTheServersMarkupInPlace() async throws {
    server.on("POST /orders", "<screen title=\"Fix it\"><text-field name=\"name\" value=\"echo\"/></screen>", status: 422)
    try await tap("bag")
    let sheet = try #require(app.visibleScreen)
    app.enter("typed", into: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet)
    try await tap("done")
    #expect(app.visibleScreen === sheet)
    #expect(sheet.title == "Fix it")
    #expect(app.value(of: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet) == "echo")
  }

  @Test func aRefreshKeepsWhatTheUserTyped() async throws {
    try await tap("bag")
    let sheet = try #require(app.visibleScreen)
    app.enter("typed", into: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet)
    await app.load(sheet)
    #expect(app.value(of: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet) == "typed")
  }

  @Test func aRefreshShowsWhatTheServerHasForAnInputThatSavesItself() async throws {
    server.on("GET /bag", """
      <screen title="Bag"><form id="f" post="/orders">
        <toggle name="offers" value="true" post="/settings"/>
        <text-field name="name"><fallback><text-field name="name" value="old"/></fallback></text-field>
      </form><button id="done" submit="f"/></screen>
      """)
    server.on("POST /settings", "", status: 500)
    try await tap("bag")
    let sheet = try #require(app.visibleScreen)
    app.enter("false", into: try #require(sheet.content?.first { $0["name"] == "offers" }), on: sheet)
    app.enter("typed", into: try #require(sheet.content?.first { $0["name"] == "name" }), on: sheet)
    #expect(try value("offers", app, sheet) == "false")
    while sheet.errorMessage == nil { try await Task.sleep(for: .milliseconds(5)) }
    try await Task.sleep(for: .milliseconds(20))
    await app.load(sheet)
    #expect(try value("offers", app, sheet) == "true")
    #expect(try value("name", app, sheet) == "typed")
  }

  @Test func theFallbackOfAKnownInputIsNotSent() async throws {
    server.on("GET /bag", """
      <screen title="Bag"><form id="f" post="/orders">
        <toggle name="offers" value="true" post="/settings"/>
        <text-field name="name"><fallback><text-field name="name" value="old"/></fallback></text-field>
      </form><button id="done" submit="f"/></screen>
      """)
    try await tap("bag")
    try await tap("done")
    #expect(server.requests.last == "POST /orders offers=true&name=")
  }

  @Test func closingFromAScreenThatIsGoneDoesNothing() async throws {
    server.on("POST /latte/heart", "", status: 204, headers: ["Nav-Close": "screen"])
    try await tap("latte")
    let gone = try #require(app.visibleScreen)
    let heart = try #require(gone.content?.first { $0.id == "heart" })
    await app.setPath([], of: app.tabs[0].layer).value
    await app.perform(heart, on: gone)
    #expect(titles == ["Menu"])
  }

  @Test func otherServersAreRefused() async throws {
    let screen = try #require(app.visibleScreen)
    for address in ["https://evil.test/", "//evil.test/", "http://shop.test:81/", "file:///etc/hosts"] {
      let element = try Element.parse(Data("<item get=\"\(address)\"/>".utf8))
      await app.perform(element, on: screen)
    }
    #expect(server.requests == ["GET /", "GET /menu"])
    #expect(titles == ["Menu"])
  }

  @Test func aScreenThatFailsToLoadSaysSo() async throws {
    server.on("GET /latte", "", status: 500)
    try await tap("latte")
    guard case .failed = app.visibleScreen?.phase else {
      Issue.record("Expected a failure")
      return
    }
    #expect(app.visibleScreen?.title == "Latte")
  }

  // MARK: Restoring

  /// What happens when the system ends the app and the user returns.
  func restarted(_ old: HyperApp) async -> HyperApp {
    let new = Self.app(server)
    await new.start(restoring: old.save())
    return new
  }

  func titles(_ app: HyperApp) -> [String] { app.tabs[0].layer.stack.flatMap(\.screens).map(\.title) }

  func value(_ name: String, _ app: HyperApp, _ screen: Screen) throws -> String {
    app.value(of: try #require(screen.content?.first { $0["name"] == name }), on: screen)
  }

  @Test func aRejectedTokenIsReplacedOnce() async throws {
    var asked: [Bool] = []
    let app = Self.app(server) { isRejected in
      asked.append(isRejected)
      return isRejected ? "new" : "old"
    }
    server.accept("Bearer new")
    await app.start()
    #expect(server.tokens.suffix(4) == ["Bearer old", "Bearer new", "Bearer old", "Bearer new"])
    #expect(asked == [false, true, false, true])
    #expect(app.visibleScreen?.title == "Menu")
  }

  @Test func a401LeadsToSigningInWhateverWasAskedFor() async throws {
    server.on("GET /sign-in", "<screen title=\"Sign in\"><button id=\"in\" post=\"/sign-in\"/></screen>")
    server.on("POST /sign-in", "<app><tab id=\"menu\" title=\"Menu\" icon=\"cup\" href=\"/menu\"/></app>")
    try await tap("latte")
    let old = try #require(app.visibleScreen)
    server.accept("nobody")
    await app.load(old)
    #expect(app.tabs.isEmpty)
    #expect(app.visibleScreen?.title == "Sign in")
    // One that was still on its way.
    let signIn = app.visibleScreen
    await app.load(old)
    #expect(app.visibleScreen === signIn)
    server.accept(nil)
    try await tap("in")
    #expect(titles == ["Menu"])
  }

  @Test func nothingIsRestoredForSomeoneWhoIsSignedOut() async throws {
    server.on("GET /sign-in", "<screen title=\"Sign in\"/>")
    try await tap("latte")
    let saved = app.save()
    server.accept("nobody")
    let new = Self.app(server)
    await new.start(restoring: saved)
    #expect(new.single?.screens.map(\.title) == ["Sign in"])
  }

  @Test func restoresStacksSheetsAndInput() async throws {
    try await tap("latte")
    try await tap("bag")
    let sheet = try #require(app.visibleScreen)
    let typed = "Zoë <\"&\"> 'x'\n\t2"
    app.enter(typed, into: try #require(sheet.content?.first { $0.tag == "text-field" }), on: sheet)
    try await tap("milk")
    let asked = server.requests.count
    let once = await restarted(app)

    #expect(server.requests.dropFirst(asked) == ["GET /", "GET /milk"], "only what is visible loads")
    #expect(titles(once) == ["Menu", "Caffè latte", "Bag", "Milk"])
    // A second time, before the form has loaded.
    let twice = await restarted(once)
    let layer = try #require(twice.tabs[0].layer.presented)
    await twice.setPath([], of: layer).value
    #expect(try value("name", twice, layer.root) == typed)
  }

  @Test func restoresInputTheServerEchoedButNotPasswordsOrSentSettings() async throws {
    func form(_ name: String) -> String {
      """
      <screen title="Bag"><form id="checkout" post="/orders">
        <text-field name="name" value="\(name)"/><text-field name="secret" kind="password"/>
        <toggle name="offers" value="true" post="/settings"/>
      </form><button id="done" submit="checkout"/></screen>
      """
    }
    server.on("GET /bag", form(""))
    server.on("POST /orders", form("Zoe"), status: 422)
    server.on("POST /settings", "", status: 204)
    try await tap("bag")
    try await tap("done")
    let before = try #require(app.visibleScreen)
    app.enter("hunter2", into: try #require(before.content?.first { $0["name"] == "secret" }), on: before)
    app.enter("false", into: try #require(before.content?.first { $0.tag == "toggle" }), on: before)
    #expect(!String(decoding: try #require(app.save()), as: UTF8.self).contains("hunter2"))

    let new = await restarted(app)
    let sheet = try #require(new.visibleScreen)
    #expect(try ["name", "secret", "offers"].map { try value($0, new, sheet) } == ["Zoe", "", "true"])
  }

  @Test func restoresASearchWithItsResults() async throws {
    server.on("GET /menu", "<screen title=\"Menu\"><search name=\"q\" get=\"/find\" target=\"#r\"/><list id=\"r\"/></screen>")
    server.on("GET /find?q=mat", "<list id=\"r\"><item id=\"matcha\"/></list>")
    let menu = try #require(app.visibleScreen)
    await app.load(menu)
    app.enter("mat", into: try #require(menu.content?.first { $0.tag == "search" }), on: menu)
    let new = await restarted(app)
    #expect(new.visibleScreen?.content?.contains { $0.id == "matcha" } == true)
  }

  @Test func restoringSurvivesAChangedServerAndBadData() async throws {
    await app.select(tab: "orders").value
    let same = await restarted(app)
    #expect(same.selectedTab == "orders")
    server.on("GET /", "<app><tab id=\"menu\" title=\"Menu\" href=\"/menu\"/></app>")
    let changed = await restarted(app)
    #expect(changed.selectedTab == "menu")

    let evil = #"{"tab":"menu","layers":[{"tab":"menu","isCover":false,"screens":[{"url":"/menu","title":"","input":{}},{"url":"https://evil.test/","title":"","input":{}}]}]}"#
    for bad in ["", "{", "{}", evil] {
      let new = Self.app(server)
      await new.start(restoring: Data(bad.utf8))
      #expect(titles(new) == ["Menu"])
    }
  }

  @Test func aRestoreWaitsForTheServer() async throws {
    try await tap("latte")
    let saved = app.save()
    server.on("GET /", "", status: 503)
    let new = Self.app(server)
    await new.start(restoring: saved)
    #expect(new.save() == saved)
    server.on("GET /", "<app><tab id=\"menu\" title=\"Menu\" href=\"/menu\"/></app>")
    await new.start()
    #expect(titles(new) == ["Menu", "Caffè latte"])
  }

  @Test func aRedirectGivesTheScreenItsLastAddress() async throws {
    server.on(
      "GET /latte", "<screen title=\"Moved\"><button id=\"next\" get=\"next\"/></screen>",
      headers: ["X-URL": "/drinks/latte"])
    server.on("GET /drinks/latte", "<screen title=\"Latte\"><button id=\"next\" get=\"next\"/></screen>")
    try await tap("latte")
    await app.load(try #require(app.visibleScreen))
    #expect(server.requests.suffix(2) == ["GET /latte", "GET /drinks/latte"])
    try await tap("next")
    #expect(server.requests.last == "GET /drinks/next")
  }
}

struct SwapTests {
  @Test(arguments: [
    ("outer", "<x/>|<c/>"), ("inner", "<b><x/></b>|<c/>"), ("append", "<b><a/><x/></b>|<c/>"),
    ("prepend", "<b><x/><a/></b>|<c/>"), ("before", "<x/>|<b><a/></b>|<c/>"),
    ("after", "<b><a/></b>|<x/>|<c/>"), ("delete", "<c/>"), ("none", "<b><a/></b>|<c/>"),
  ])
  func styles(style: String, expected: String) throws {
    var tree = try Element.parse(Data("<root><b id=\"b\"><a/></b><c/></root>".utf8))
    let content = [try Element.parse(Data("<x/>".utf8))]
    #expect(tree.swap(.id("b"), try #require(SwapStyle(rawValue: style)), with: content))
    #expect(tree.children.map(\.outline).joined(separator: "|") == expected)
  }
}

extension Element {
  fileprivate var outline: String {
    children.isEmpty ? "<\(tag)/>" : "<\(tag)>\(children.map(\.outline).joined())</\(tag)>"
  }
}
