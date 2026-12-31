import Foundation
import Testing

@testable import HyperNative

@MainActor
struct LinksTests {
  private let server = FakeServer()
  private let base = URL(string: "http://shop.test/menu/")!

  @MainActor final class Outside {
    var opened: [String] = []
    var canOpen = true
  }

  /// An app whose home screen has these elements.
  private func start(_ xml: String, _ outside: Outside) async -> HyperApp {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\">\(xml)</screen>")
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: [],
      cache: ScreenCache(storage: MemoryStorage()), schemes: ["mailto", "javascript"],
      openExternally: {
        outside.opened.append($0.absoluteString)
        return outside.canOpen
      })
    await app.start()
    return app
  }

  private func tap(_ id: String, _ app: HyperApp) async {
    let screen = app.visibleScreen!
    await app.tap(screen.content!.first { $0.id == id }!, on: screen)
  }

  @Test func httpAlwaysOpensAndOtherSchemesOnlyIfTheAppListsThem() {
    let none = Schemes()
    #expect(none.resolve("https://a.test/", from: base)?.absoluteString == "https://a.test/")
    #expect(none.resolve("HTTPS://a.test/", from: base) != nil)
    #expect(none.resolve("help.pdf", from: base)?.absoluteString == "http://shop.test/menu/help.pdf")
    #expect(none.resolve("mailto:a@b.test", from: base) == nil)
    let some = Schemes(["MailTo", "webcal://", "sms:"])
    #expect(some.resolve("mailto:a@b.test?subject=Hi there", from: base)?.scheme == "mailto")
    #expect(some.resolve("WEBCAL://a.test/c.ics", from: base) != nil)
    #expect(some.resolve("sms:+15550100", from: base)?.absoluteString == "sms:+15550100")
    #expect(some.resolve("tel:+15550100", from: base) == nil)
  }

  @Test func noSettingAllowsASchemeThatRunsCode() {
    let schemes = Schemes(["javascript", " JavaScript:", "java\nscript", "data", "vbscript", "blob", "file", ""])
    for address in [
      "javascript:alert(1)", "JAVASCRIPT:alert(1)", " \n\tjavascript:alert(1)", "java\nscript:alert(1)", "java\tscript:alert(1)",
      "data:text/html,x", "DATA:text/html,x", "vbscript:x", "blob:http://shop.test/1", "file:///etc/passwd", "File:///x",
    ] {
      let url = schemes.resolve(address, from: base)
      // Broken up, it is not a scheme here but a path.
      #expect(url == nil || url?.scheme == "http", "\(address)")
    }
  }

  @Test func theUserIsToldIfNothingCanOpenIt() async {
    let outside = Outside()
    let app = await start("<button id=\"mail\" get=\"mailto:a@b.test\" open=\"browser\"/>", outside)
    await tap("mail", app)
    #expect(outside.opened == ["mailto:a@b.test"])
    #expect(app.message == nil)
    outside.canOpen = false
    await tap("mail", app)
    #expect(app.message?.text == "No app on this device can open this.")
  }

  @Test func aSchemeThatIsNotAllowedDoesNothing() async {
    let outside = Outside()
    let app = await start(
      "<button id=\"call\" get=\"tel:1\" open=\"browser\"/><button id=\"evil\" get=\"javascript:alert(1)\" open=\"browser\"/>", outside)
    await tap("call", app)
    await tap("evil", app)
    #expect(outside.opened.isEmpty)
    #expect(app.message == nil)
  }

  @Test func aResponseClosesASheetAndOpensTheBrowser() async {
    let outside = Outside()
    server.on("GET /sheet", "<screen title=\"Sheet\"><button id=\"go\" post=\"/connect\"/></screen>")
    let app = await start("<button id=\"open\" get=\"/sheet\" open=\"sheet\"/>", outside)
    for (address, expected) in [
      ("https://a.test/x?y=1", ["https://a.test/x?y=1"]), ("/file.pdf", ["http://shop.test/file.pdf"]), ("tel:1", []),
      ("javascript:alert(1)", []),
    ] {
      server.on("POST /connect", "", status: 204, headers: ["Nav-Close": "sheet", "Nav-Open": "browser \(address)"])
      outside.opened = []
      await tap("open", app)
      await tap("go", app)
      #expect(outside.opened == expected)
      #expect(app.single?.presented == nil)
      #expect(app.visibleScreen?.title == "Home")
    }
  }

  @Test func sharingAndCopyingNeedNoRequest() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on(
      "GET /home",
      "<screen><menu><button id=\"share\" share=\"https://a.test/7\"/></menu><item id=\"copy\" copy=\"K7&#10;é\"/></screen>")
    var (shared, copied): ([Shared], [String]) = ([], [])
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: [],
      cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true },
      share: { shared.append($0) }, copy: { copied.append($0) })
    await app.start()
    for id in ["share", "copy"] { #expect(app.visibleScreen!.content!.first { $0.id == id }!.isTappable) }
    await tap("share", app)
    #expect(shared.flatMap(\.items) as? [URL] == [URL(string: "https://a.test/7")!])
    #expect([shared[0].url?.absoluteString, shared[0].subject] == [nil, nil])
    #expect(app.message == nil)
    await tap("copy", app)
    #expect(copied == ["K7\né"])
    #expect(app.message?.text == "Copied")
    #expect(server.requests == ["GET /", "GET /home"])
  }

  @Test func anAddressAndASubjectAreSharedWithTheText() async throws {
    server.on("GET /", "<app href=\"/menu/home\"/>")
    server.on(
      "GET /menu/home",
      """
      <screen><button id="all" share="Come along" share-url="https://a.test/7" share-subject="Lunch"/>
      <button id="link" share-url="7?a=b"/><button id="bad" share="Text" share-url="mailto:a@b.test"/>
      <button id="worse" share-url="javascript:alert(1)"/><button id="text" share="See https://a.test/7"/>
      <button id="none" share-subject="Lunch"/></screen>
      """)
    var shared: [Shared] = []
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: [],
      cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true }, share: { shared.append($0) })
    await app.start()
    #expect(app.visibleScreen!.content!.first { $0.id == "link" }!.isTappable)
    #expect(!app.visibleScreen!.content!.first { $0.id == "none" }!.isTappable)
    for id in ["all", "link", "bad", "worse", "text"] { await tap(id, app) }
    let seen = shared.map { "\($0.items.map { "\(type(of: $0)) \($0)" }), \($0.subject ?? "-")" }
    #expect(seen == [
      "[\"String Come along\", \"URL https://a.test/7\"], Lunch", "[\"URL http://shop.test/menu/7?a=b\"], -",
      "[\"String Text\"], -", "[\"String See https://a.test/7\"], -",
    ])
    #expect(server.requests == ["GET /", "GET /menu/home"])
  }
}
