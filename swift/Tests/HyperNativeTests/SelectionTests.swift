import Foundation
import Testing

@testable import HyperNative

/// The same rules as selection.test.ts, SelectionTest.kt and selection_test.dart. ControlViewTests tests how it looks.
@MainActor
final class SelectionTests {
  let server = FakeServer()
  var app: HyperApp!
  var held: Set<String> = []

  /// An app with one screen.
  func start() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on(
      "GET /home",
      """
      <screen><chip id="a" put="/size/a" select="true" group="size" selected="true">A</chip>
      <chip id="b" put="/size/b" select="true" group="size">B</chip><chip id="c" put="/size/c" select="true" group="size">C</chip>
      <chip id="d" put="/size/d" select="true">D</chip><chip id="n" put="/size/n" selected="false">N</chip>
      <chip id="f" get="/list/f" target="#list" select="true" group="list">F</chip>
      <chip id="g" get="/list/g" target="#list" select="true" group="list">G</chip><text id="list">All</text></screen>
      """)
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:],
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
    await app.start()
  }

  var visible: Screen { app.visibleScreen! }
  /// Those that look selected.
  var selected: String {
    ["a", "b", "c", "d", "n", "f", "g"]
      .filter { id in visible.guesses.isSelected(visible.content!.first { $0.id == id }!) }.joined().uppercased()
  }
  var list: String? { visible.content?.first { $0.id == "list" }?.text }
  func press(_ id: String) async throws {
    let element = try #require(visible.content?.first { $0.id == id })
    Task { await app.tap(element, on: visible) }
    try await wait(10)
  }
  /// Holds the next answer to a request back until it is let go.
  func hold(_ request: String) {
    held.insert(request)
    server.during(request) { while self.held.contains(request) { try? await Task.sleep(for: .milliseconds(2)) } }
  }
  func letGo(_ request: String) async throws {
    held.remove(request)
    try await wait(60)
  }
  func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

  @Test func aControlThatSelectsItselfDoesSoAtTheTapAndTheLastOneOfItsGroupNoLongerIs() async throws {
    let requests = ["b", "d", "n"].map { "PUT /size/\($0)" }
    for each in requests { server.on(each, "", status: 204) }
    await start()
    for each in requests { hold(each) }
    try await press("b")
    #expect(selected == "B")
    try await press("d")
    try await press("n")
    #expect(selected == "BD")
    for each in requests { try await letGo(each) }
    #expect(selected == "BD")
    try await press("d")
    #expect(selected == "B")
  }

  @Test func aFailureBringsBackWhatWasSelectedAndSaysSo() async throws {
    server.on("PUT /size/b", "", status: 500)
    await start()
    hold("PUT /size/b")
    try await press("b")
    #expect(selected == "B")
    try await letGo("PUT /size/b")
    #expect(selected == "A")
    #expect(visible.errorMessage != nil)
  }

  @Test func whatTheServerAnswersWins() async throws {
    server.on("PUT /size/b", ##"<response><update target="#b" selected="false"/><update target="#c" selected="true"/></response>"##)
    await start()
    try await press("b")
    try await wait(50)
    #expect(selected == "C")
  }

  @Test func theLastOfSeveralQuickTapsCountsForTheServerToo() async throws {
    server.on("PUT /size/b", ##"<response><update target="#a" selected="false"/><update target="#b" selected="true"/></response>"##)
    server.on("PUT /size/c", "", status: 204)
    await start()
    hold("PUT /size/b")
    hold("PUT /size/c")
    try await press("b")
    try await press("c")
    #expect(selected == "C")
    #expect(server.requests.dropFirst(2) == ["PUT /size/b"])
    try await letGo("PUT /size/b")
    #expect(selected == "C")
    #expect(server.requests.dropFirst(2) == ["PUT /size/b", "PUT /size/c"])
    try await letGo("PUT /size/c")
    #expect(selected == "C")
  }

  @Test func whenTheLastOfSeveralQuickTapsFailsTheOneBeforeStaysAndAFailureBeforeItDoesNotMatter() async throws {
    server.on("PUT /size/b", "", status: 204)
    server.on("PUT /size/c", "", status: 500)
    await start()
    hold("PUT /size/b")
    try await press("b")
    try await press("c")
    try await letGo("PUT /size/b")
    #expect(selected == "B")
    #expect(visible.errorMessage != nil)
    await start()
    hold("PUT /size/c")
    try await press("c")
    try await press("b")
    try await letGo("PUT /size/c")
    #expect(selected == "B")
    #expect(visible.errorMessage == nil)
  }

  @Test func anAnswerThatComesAfterThatOfALaterTapIsIgnored() async throws {
    server.on("GET /list/f", #"<text id="list">Only F</text>"#)
    server.on("GET /list/g", #"<text id="list">Only G</text>"#)
    await start()
    hold("GET /list/f")
    try await press("f")
    try await press("g")
    try await wait(50)
    #expect(selected == "AG")
    #expect(list == "Only G")
    try await letGo("GET /list/f")
    #expect(selected == "AG")
    #expect(list == "Only G")
  }
}
