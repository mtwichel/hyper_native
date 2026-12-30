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
}
