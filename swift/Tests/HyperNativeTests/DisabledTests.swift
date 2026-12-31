import Foundation
import Testing

@testable import HyperNative

/// The same rules as disabled.test.ts, DisabledTest.kt and disabled_test.dart.
@MainActor
final class DisabledTests {
  let server = FakeServer()
  var app: HyperApp!

  /// An app with one screen.
  func start(_ content: String) async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen>\(content)</screen>")
    server.on("POST /do", "", status: 204)
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: ["text-field": { _ in "" }, "toggle": { _ in "false" }, "hidden": { _ in "" }, "multi-picker": { _ in "" }],
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
    await app.start()
  }

  var visible: Screen { app.visibleScreen! }
  var requests: [String] { Array(server.requests.dropFirst(2)) }
  func find(_ id: String) throws -> Element { try #require(visible.content?.first { $0.id == id }) }
  func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

  @Test func aDisabledControlDoesNothingHoweverItWouldRun() async throws {
    await start(
      """
      <button id="tap" post="/do" disabled="true" confirm="Sure?"/><link id="share" share="x" disabled="true"/>
      <text id="appear" post="/do" trigger="appear" disabled="true"/><text id="poll" post="/do" trigger="every 5s" disabled="true"/>
      <text-field id="input" name="n" value="a" put="/do" disabled="true"/>
      <text-field id="search" name="c" value="b" disabled="true"><option value="x" label="X" post="/do"/></text-field>
      """)
    await app.tap(try find("tap"), on: visible)
    #expect(visible.confirming == nil)
    await app.perform(try find("tap"), on: visible)
    await app.perform(try find("share"), on: visible)
    await app.appear(try find("appear"), on: visible)
    await app.poll(try find("poll"), on: visible)
    app.enter("z", into: try find("input"), on: visible)
    app.choose(Option(value: "x", label: "X"), for: try find("search"), on: visible)
    try await wait(50)
    #expect(app.value(of: try find("input"), on: visible) == "a")
    #expect(app.value(of: try find("search"), on: visible) == "b")
    #expect(requests == [])
  }

  @Test func aFormIsNotSentThroughADisabledButtonOrWhileItIsDisabledItself() async throws {
    await start(
      """
      <form id="f" post="/do"><text-field id="n" name="n"/><button id="off" submit="true" disabled="true"/></form>
      <form id="g" post="/do" trigger="change" disabled="true"><text-field id="m" name="m"/><button id="on" submit="true"/></form>
      """)
    await app.tap(try find("off"), on: visible)
    await app.tap(try find("on"), on: visible)
    app.enter("z", into: try find("m"), on: visible)
    try await wait(50)
    #expect(requests == [])
  }

  @Test func theValueOfADisabledInputIsNotSentAndAHiddenOneCanStandIn() async throws {
    await start(
      """
      <form id="f" post="/do"><text-field name="a" value="1" disabled="true"/><hidden name="a" value="2"/>
      <hidden name="b" value="3" disabled="true"/><multi-picker name="c" marker="d" disabled="true"/><toggle name="e"/>
      <button id="go" submit="true"/></form>
      """)
    await app.tap(try find("go"), on: visible)
    #expect(requests == ["POST /do a=2&e=false"])
  }

  @Test func anUpdateTurnsAControlOffAndOnAlsoWhileItsChangeOrItsQuestionWaits() async throws {
    await start(
      """
      <text-field id="n" name="n" put="/do"/><button id="ask" post="/do" confirm="Sure?"/>
      <text id="late" post="/do" trigger="appear" disabled="true"/><button id="flip" post="/flip"/>
      """)
    server.on(
      "POST /flip",
      """
      <response><update target="#n" disabled="true"/><update target="#ask" disabled="true"/><update target="#late" disabled="false"/></response>
      """)
    await app.appear(try find("late"), on: visible)
    app.enter("z", into: try find("n"), on: visible, delay: .milliseconds(100))
    await app.tap(try find("ask"), on: visible)
    let question = try #require(visible.confirming)
    await app.tap(try find("flip"), on: visible)
    await app.perform(question, on: visible)
    try await wait(200)
    #expect(requests == ["POST /flip"])
    await app.appear(try find("late"), on: visible)
    #expect(requests == ["POST /flip", "POST /do"])
  }
}
