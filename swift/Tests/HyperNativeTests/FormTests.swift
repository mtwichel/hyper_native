import Foundation
import Testing

@testable import HyperNative

/// The same rules as forms.test.ts, FormTest.kt and forms_test.dart.
@MainActor
final class FormTests {
  let server = FakeServer()
  var app: HyperApp!

  /// An app with one screen.
  func start(_ screen: String) async {
    server.on("GET /", "<app href=\"/form\"/>")
    server.on("GET /form", screen)
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: ["text-field": { _ in "" }, "toggle": { _ in "false" }, "hidden": { _ in "" }],
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in })
    await app.start()
  }

  var visible: Screen { app.visibleScreen! }
  func find(_ id: String) throws -> Element { try #require(visible.content?.first { $0.id == id }) }
  func named(_ name: String) throws -> Element { try #require(visible.content?.first { $0["name"] == name }) }
  func tap(_ id: String) async throws { await app.tap(try find(id), on: visible) }

  func enter(_ value: String, _ name: String, delay: Duration = .zero) throws {
    app.enter(value, into: try named(name), on: visible, delay: delay)
  }
  func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

  @Test func aHiddenValueIsSentAndAnUpdateCanChangeIt() async throws {
    await start(
      """
      <screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list>
      <button id="save" submit=""/></form></screen>
      """)
    server.on("POST /save", "<update target=\"#version\" value=\"8\"/>")
    try await tap("save")
    try await tap("save")
    #expect(server.requests.dropFirst(2) == ["POST /save version=7&name=", "POST /save version=8&name="])
    #expect(!String(decoding: try #require(app.save()), as: UTF8.self).contains("version"))
  }

  @Test func anInputCanSendItsWholeForm() async throws {
    await start(
      """
      <screen><form post="/save"><hidden name="id" value="7"/><text-field name="start" get="/times" include="form" target="#end"/>
      <text-field name="title"/></form><text id="end"/></screen>
      """)
    server.on("GET /times?id=7&start=9&title=Tea", "<text id=\"end\">10</text>")
    try enter("Tea", "title")
    try enter("9", "start")
    try await wait(50)
    #expect(server.requests.last == "GET /times?id=7&start=9&title=Tea")
    #expect(try find("end").text == "10")
  }

  @Test func aFormAsksWhenAnInputChangesOnceTheTypingPauses() async throws {
    await start(
      """
      <screen><form post="/price" trigger="change" target="#price"><text-field name="a"/><text-field name="b"/></form>
      <text id="price"/></screen>
      """)
    server.on("POST /price", "<text id=\"price\">3</text>")
    try enter("1", "a", delay: .milliseconds(30))
    try enter("2", "b", delay: .milliseconds(30))
    try await wait(120)
    #expect(server.requests.dropFirst(2) == ["POST /price a=1&b=2"])
    #expect(try find("price").text == "3")
  }

  @Test func anAnswerKeepsWhatWasTypedWhileItWasOnItsWay() async throws {
    await start(
      """
      <screen><form id="f"><text-field name="a" post="/calc" include="form" target="#f"/><text-field name="b"/>
      <text-field name="p" kind="password"/></form></screen>
      """)
    server.on(
      "POST /calc",
      """
      <form id="f"><text-field name="a" value="10"/><text-field name="b" value="old"/><text-field name="p" kind="password"/></form>
      """)
    server.during("POST /calc") { try? self.enter("new", "b") }
    try enter("secret", "p")
    try enter("1", "a")
    try await wait(50)
    #expect(try ["a", "b", "p"].map { app.value(of: try named($0), on: visible) } == ["10", "new", "secret"])
  }

  @Test func aChangeIsSentEvenIfAnAnswerReplacedItsFormMeanwhile() async throws {
    await start(
      """
      <screen><form post="/price" trigger="change" target="this"><text-field name="a"/><text-field name="b"/></form></screen>
      """)
    server.on(
      "POST /price",
      """
      <form post="/price" trigger="change" target="this"><text-field name="a" value="1"/><text-field name="b"/></form>
      """)
    server.during("POST /price") { try? self.enter("2", "b", delay: .milliseconds(30)) }
    try enter("1", "a")
    try await wait(150)
    #expect(server.requests.last == "POST /price a=1&b=2")
    #expect(server.requests.count == 4)
  }

  @Test func aSubmitButtonCanHaveItsOwnAddress() async throws {
    await start(
      """
      <screen><form id="order" post="/price" trigger="change" target="#price"><text-field name="a"/></form>
      <text id="price"/><button id="buy" submit="order" post="/orders" target="this"/></screen>
      """)
    server.on("POST /orders", "<text id=\"buy\">Thanks</text>")
    try enter("1", "a", delay: .milliseconds(30))
    try await tap("buy")
    try await wait(80)
    #expect(server.requests.dropFirst(2) == ["POST /orders a=1"])
    #expect(try find("buy").text == "Thanks")
  }
}
