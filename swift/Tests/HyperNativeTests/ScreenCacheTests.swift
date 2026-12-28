import Foundation
import Testing

@testable import HyperNative

/// "The on-device cache" in docs/protocol.md. ScreenCacheTest.kt and screen_cache_test.dart have
/// the same tests, in the same order.
@MainActor
final class ScreenCacheTests {
  let server = FakeServer()
  let storage = MemoryStorage()
  var time = Date(timeIntervalSince1970: 1_000_000)
  var token: String?
  var app: HyperApp!

  static let most = "max-age=0, stale-while-revalidate=100, stale-if-error=1000"

  init() async {
    server.on(
      "GET /", "<app><tab id=\"home\" title=\"Home\" href=\"/home\"/><tab id=\"more\" title=\"More\" href=\"/more\"/></app>",
      headers: ["Cache-Control": Self.most, "ETag": "\"app\""])
    server.on("GET /more", "<screen title=\"More\"/>")
    server.on("GET /home", "<screen title=\"Home\"><item id=\"open\" get=\"/a\"/></screen>")
    page("A1", "max-age=60, stale-while-revalidate=100, stale-if-error=1000")
    await restart()
  }

  /// What `/a` answers from now on.
  func page(_ title: String, _ times: String, groups: String = "a", status: Int = 200) {
    server.on(
      "GET /a", "<screen title=\"\(title)\"><text-field name=\"n\"/><text id=\"t\">\(title)</text></screen>", status: status,
      headers: ["Cache-Control": times, "ETag": "\"\(title)\"", "Cache-Groups": "\"\(groups)\""])
  }

  /// Starts the app as if its process had ended.
  func restart(restoring: Data? = nil, patience: Duration = .seconds(5), withToken: Bool = false) async {
    let cache = ScreenCache(storage: storage) { [unowned self] in time }
    let give: BearerToken = { _ in self.token }
    app = HyperAppTests.app(server, token: withToken ? give : nil, cache: cache, patience: patience)
    await app.start(restoring: restoring)
  }

  var title: String? { app.visibleScreen?.title }
  var screen: Screen { app.visibleScreen! }
  /// How `/a` was asked for so far.
  var asked: [String] { server.requests.filter { $0.hasPrefix("GET /a") } }
  func pass(_ seconds: Double) { time += seconds }

  func open() async {
    await app.tap(screen.content!.first { $0.id == "open" }!, on: screen)
  }
  func back() async { await app.setPath([], of: app.tabs[0].layer).value }
  func reopen() async {
    await back()
    await open()
  }
  func perform(_ xml: String) async {
    await app.perform(try! Element.parse(Data(xml.utf8)), on: screen)
  }

  @Test func aFreshCopyNeedsNoRequest() async {
    await open()
    pass(59)
    await reopen()
    #expect(title == "A1")
    #expect(asked.count == 1)
    // The user asks for it, so the server is asked too.
    await app.load(screen)
    #expect(asked == ["GET /a", "GET /a 304"])
  }

  @Test func nothingIsKeptUnlessTheServerSaysSo() async {
    for times in ["", "no-cache", "no-store, max-age=60", "max-age=0", "private"] {
      page("A1", times)
      let before = asked.count
      await reopen()
      await reopen()
      #expect(asked.suffix(from: before) == ["GET /a", "GET /a"], "\(times)")
    }
  }

  @Test func anOlderCopyShowsWhileANewOneLoads() async {
    await open()
    page("A2", Self.most)
    pass(60)
    var shown: String?
    server.during("GET /a") { shown = self.title }
    await reopen()
    #expect(shown == "A1")
    #expect(title == "A2")
    #expect(screen.outdatedSince == nil)
  }

  @Test func typingIntoACopyIsKept() async {
    await open()
    page("A2", Self.most)
    pass(60)
    server.during("GET /a") {
      self.app.enter("typed", into: self.screen.content!.first { $0.tag == "text-field" }!, on: self.screen)
    }
    await reopen()
    #expect(title == "A2")
    #expect(app.value(of: screen.content!.first { $0.tag == "text-field" }!, on: screen) == "typed")
  }

  @Test func anUnchangedScreenIsNotDrawnAgain() async {
    await open()
    pass(60)
    var uid: Int?
    server.during("GET /a") { uid = self.screen.content?.uid }
    await reopen()
    #expect(asked.last == "GET /a 304")
    #expect(screen.content?.uid == uid)
    // It counts as new again.
    pass(59)
    await reopen()
    #expect(asked.count == 2)
  }

  @Test func a304BringsBackWhatTheServerSent() async {
    await open()
    server.on("POST /x", "<update target=\"#t\"><text id=\"t\">Changed</text></update>")
    await perform("<button post=\"/x\"/>")
    #expect(screen.content?.first { $0.id == "t" }?.text == "Changed")
    await app.load(screen)
    #expect(asked.last == "GET /a 304")
    #expect(screen.content?.first { $0.id == "t" }?.text == "A1")
  }

  @Test func withNoConnectionAnOldCopySaysSo() async {
    await open()
    let made = time
    pass(1059)
    server.isDown = true
    await reopen()
    #expect(title == "A1")
    #expect(screen.outdatedSince == made)
    // Coming back tries again, however soon.
    server.isDown = false
    page("A2", Self.most)
    await app.comeBack(after: .seconds(1))
    #expect(title == "A2")
    #expect(screen.outdatedSince == nil)
  }

  @Test func aCopyThatIsTooOldIsNotShown() async {
    await open()
    pass(1060)
    server.isDown = true
    await reopen()
    #expect(screen.phase != .loaded)
    #expect(screen.content == nil)
  }

  @Test func aServerInTroubleCountsAsNoConnection() async {
    await open()
    pass(500)
    page("Sorry", "no-store", status: 503)
    await reopen()
    #expect(title == "A1")
    #expect(screen.outdatedSince != nil)
    // Not when its own answer says that old copies are wrong.
    page("A3", "max-age=1, stale-if-error=1000, must-revalidate")
    await app.load(screen)
    pass(5)
    server.isDown = true
    await reopen()
    #expect(screen.content == nil)
  }

  @Test func aSlowServerIsNotWaitedFor() async {
    await restart(patience: .milliseconds(10))
    await open()
    page("A2", Self.most)
    pass(500)
    var shown: String?
    server.during("GET /a") {
      while self.screen.content == nil { try? await Task.sleep(for: .milliseconds(2)) }
      shown = self.title
      #expect(self.screen.outdatedSince != nil)
    }
    await reopen()
    #expect(shown == "A1")
    #expect(title == "A2")
    #expect(screen.outdatedSince == nil)
  }

  @Test func aLiveScreenThatCantBeRefreshedSaysSo() async {
    page("A1", "no-store")
    await open()
    let made = time
    server.isDown = true
    pass(100)
    await app.load(screen)
    #expect(title == "A1")
    #expect(screen.outdatedSince == made)
  }

  @Test func aScreenThatHasGoneReplacesItsCopy() async {
    await open()
    pass(60)
    page("Gone", "no-cache", status: 404)
    await reopen()
    #expect(title == "Gone")
    server.isDown = true
    await reopen()
    #expect(screen.content == nil)
  }

  @Test func aChangeDeletesTheCopiesItNames() async {
    server.on("POST /x", "", status: 204, headers: ["Cache-Group-Invalidation": "\"a\""])
    server.on("POST /y", "", status: 204, headers: ["Cache-Group-Invalidation": "\"b\""])
    server.on("POST /a", "", status: 204)
    for (change, isDeleted) in [("/x", true), ("/y", false), ("/a", true)] {
      await reopen()
      await back()
      let before = asked.count
      await perform("<button post=\"\(change)\"/>")
      await open()
      #expect((asked.count > before) == isDeleted, "\(change)")
    }
  }

  @Test func anAnswerFromBeforeAChangeIsNotKept() async {
    server.on("POST /x", "", status: 204, headers: ["Cache-Group-Invalidation": "\"a\""])
    server.during("GET /a") {
      let opened = self.screen
      await self.back()
      await self.perform("<button post=\"/x\"/>")
      _ = opened
    }
    await open()
    await open()
    #expect(asked == ["GET /a", "GET /a"])
  }

  @Test func theAppOpensWithNoConnection() async {
    server.isDown = true
    pass(500)
    await restart()
    #expect(app.tabs.map(\.id) == ["home", "more"])
    #expect(app.shellError == nil)
    pass(501)
    await restart()
    #expect(app.shellError != nil)
  }

  @Test func newTabsArriveWithoutMovingTheUser() async {
    await open()
    let saved = app.save()
    server.on(
      "GET /", "<app><tab id=\"home\" title=\"Start\" badge=\"1\" href=\"/home\"/><tab id=\"new\" title=\"New\" href=\"/new\"/></app>",
      headers: ["Cache-Control": Self.most])
    var before: [String] = []
    var path: [Screen] = []
    server.during("GET /") {
      before = self.app.tabs.map(\.id)
      path = self.app.tabs[0].layer.path
    }
    await restart(restoring: saved)
    #expect(before == ["home", "more"])
    #expect(app.tabs.map(\.id) == ["home", "new"])
    #expect(app.tabs[0].element["title"] == "Start")
    #expect(app.tabs[0].element["badge"] == "1")
    #expect(app.tabs[0].layer.path == path)
    #expect(path.count == 1)
    #expect(title == "A1")
  }

  @Test func aSelectedTabThatHasGoneLeadsToTheFirst() async {
    await app.select(tab: "more").value
    let saved = app.save()
    server.on("GET /", "<app><tab id=\"home\" title=\"Home\" href=\"/home\"/></app>")
    await restart(restoring: saved)
    #expect(app.selectedTab == "home")
    #expect(title == "Home")
  }

  @Test func signingInOrOutEmptiesTheCache() async {
    server.on("POST /sign-out", "<app href=\"/sign-in\"/>")
    server.on("GET /sign-in", "<screen title=\"Sign in\"/>")
    await open()
    #expect(storage.files.count == 3)
    // An answer for the old user that is still on its way.
    let old = screen
    server.during("GET /a") { await self.perform("<button post=\"/sign-out\"/>") }
    await app.load(old)
    #expect(title == "Sign in")
    #expect(Array(storage.files.keys) == ["index.json"])
    server.isDown = true
    await restart()
    #expect(app.shellError != nil)
  }

  @Test func a401AtTheStartReplacesACopiedShell() async {
    server.on("GET /sign-in", "<screen title=\"Sign in\"/>")
    server.accept("nobody")
    await restart()
    #expect(app.tabs.isEmpty)
    #expect(title == "Sign in")
    #expect(Array(storage.files.keys) == ["index.json"])
  }

  @Test func copiesGoWithTheToken() async {
    token = "one"
    await restart(withToken: true)
    await open()
    server.isDown = true
    await restart(withToken: true)
    #expect(app.shellError == nil)
    token = nil
    await restart(withToken: true)
    #expect(app.shellError != nil)
    #expect(Array(storage.files.keys) == ["index.json"])
  }

  @Test func aTokenThatCantBeRenewedStillHasAUser() async {
    struct NoConnection: Error {}
    token = "one"
    await restart(withToken: true)
    let cache = ScreenCache(storage: storage) { self.time }
    app = HyperAppTests.app(server, token: { _ in throw NoConnection() }, cache: cache)
    await app.start()
    #expect(app.tabs.count == 2)
  }

  // MARK: Keeping

  func answer(_ path: String, _ headers: [String: String]) -> HTTPURLResponse {
    HTTPURLResponse(
      url: URL(string: "http://shop.test\(path)")!, statusCode: 200, httpVersion: nil,
      headerFields: ["Cache-Control": "max-age=60"].merging(headers) { $1 })!
  }

  @Test func whatWasUsedLongestAgoGoesFirst() async {
    let storage = MemoryStorage()
    let cache = ScreenCache(storage: storage, limit: 100) { self.time }
    await cache.open(catalogs: "1")
    let url = { (path: String) in URL(string: "http://shop.test\(path)")! }
    func store(_ path: String, _ size: Int, _ headers: [String: String] = [:]) {
      pass(1)
      let response = answer(path, headers)
      cache.store("screen", asked: response.url!, response, Data(count: size), since: cache.clock, withToken: false)
    }
    store("/1", 40)
    store("/2", 40)
    pass(1)
    _ = await cache.find("screen", url("/1"))
    store("/3", 40)
    store("/4", 101)
    store("/5", 1, ["Vary": "*"])
    #expect(["/1", "/2", "/3", "/4", "/5"].filter { cache.contains("screen", url($0)) } == ["/1", "/3"])
    #expect(storage.files.count == 3)
    // The shell and a screen at the same URL are apart, and a part after # is nothing to the server.
    #expect(!cache.contains("app", url("/1")))
    #expect(cache.contains("screen", url("/1#top")))

    // Made earlier than it arrived.
    store("/1", 10, ["Age": "59"])
    pass(1)
    #expect(await cache.find("screen", url("/1")) == nil)
    // The clock was moved back.
    pass(-1000)
    #expect(await cache.find("screen", url("/3")) == nil)
    pass(1000)

    let next = ScreenCache(storage: storage) { self.time }
    await next.open(catalogs: "1")
    #expect(next.contains("screen", url("/3")))
    #expect(!next.contains("screen", url("/1")))
    let updated = ScreenCache(storage: storage) { self.time }
    await updated.open(catalogs: "2")
    #expect(!updated.contains("screen", url("/3")))
    #expect(storage.files.count == 1)
  }

  @Test func filesAreReadBack() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let files = FileCacheStorage(folder: folder)
    files.write("a", Data("1".utf8))
    files.write("b", Data("2".utf8))
    files.write("a", Data("3".utf8))
    #expect(await files.read("a") == Data("3".utf8))
    files.delete(["a", "never"])
    files.write("c", Data())
    files.keepOnly(["b"])
    #expect(await files.read("a") == nil)
    #expect(await files.read("c") == nil)
    #expect(await files.read("b") == Data("2".utf8))
  }
}
