import Foundation
import Testing

@testable import HyperNative

@MainActor
final class EventTests {
  let server = FakeServer()
  let storage = MemoryStorage()
  var events: [HyperEvent] = []
  var app: HyperApp!

  init() async {
    server.on(
      "GET /", "<app><tab id=\"home\" title=\"Home\" href=\"/home\"/><tab id=\"more\" title=\"More\" href=\"/more\"/></app>")
    server.on(
      "GET /home",
      """
      <screen title="Home">
        <button id="open" get="/item?from=home" open="push"/>
        <form id="find" get="/results" open="push"><text-field name="q"/><button id="go" submit=""/></form>
        <form id="save" post="/save"><text-field name="secret"/></form>
        <button id="send" submit="save"/>
        <button id="copy" copy="K7"/>
        <button id="lost" get="/lost" open="push"/>
        <button id="again" get="/item" open="replace"/>
        <button id="live" get="/live" target="this" trigger="every 5s"/>
        <countdown id="over" seconds="0" get="/over" target="this"/>
      </screen>
      """)
    server.on("GET /item?from=home", "<screen title=\"Item\"><button id=\"done\" close=\"screen\"/></screen>")
    server.on("GET /item", "<screen title=\"Item\"/>")
    server.on("GET /results?q=hush", "<screen title=\"Results\"/>")
    server.on("GET /more", "<screen title=\"More\"/>")
    server.on("POST /save", "", status: 204)
    app = newApp()
    await app.start()
  }

  private func newApp() -> HyperApp {
    HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: ["text-field": { _ in "" }], catalogs: ["core/1"],
      onEvent: { [weak self] in self?.events.append($0) }, cache: ScreenCache(storage: storage),
      openExternally: { _ in true })
  }

  /// What happened since the last time, as short lines.
  private func told() -> [String] {
    defer { events = [] }
    return events.map { event in
      let url = event.url.absoluteString.replacingOccurrences(of: "http://shop.test", with: "")
      return [event.kind.rawValue, event.method, url, event.status.map(String.init), event.id].compactMap { $0 }
        .joined(separator: " ")
    }
  }

  private func find(_ id: String) -> Element { app.visibleScreen!.content!.first { $0.id == id }! }
  private func tap(_ id: String) async { await app.tap(find(id), on: app.visibleScreen!) }

  @Test func aScreenIsToldAboutWhenItShowsAlsoByGoingBackAndInAnotherTab() async {
    #expect(told() == ["screen /home 200"])
    await tap("open")
    #expect(told() == ["control GET /item open", "screen /item 200"])
    await app.setPath([], of: app.tabs[0].layer).value
    #expect(told() == ["screen /home 200"])
    await app.select(tab: "more").value
    await app.select(tab: "home").value
    #expect(told() == ["screen /more 200", "screen /home 200"])
    await app.load(app.visibleScreen!)
    #expect(told() == [])
    await tap("again")
    #expect(told() == ["control GET /item again", "screen /item 200"])
  }

  @Test func aControlIsToldAboutWhenTheUserUsedIt() async {
    _ = told()
    await tap("copy")
    await tap("send")
    #expect(told() == ["control /home copy", "control POST /save send"])
    await app.poll(find("live"), on: app.visibleScreen!)
    #expect(told() == ["failure GET /live 404"])
    await app.runDue(on: app.visibleScreen!)
    #expect(told() == ["failure GET /over 404"])
    await tap("open")
    _ = told()
    await tap("done")
    #expect(told() == ["control /item done", "screen /home 200"])
  }

  @Test func valuesOfFormsAreLeftOut() async {
    _ = told()
    app.enter("hush", into: find("find").first { $0.tag == "text-field" }!, on: app.visibleScreen!)
    await tap("go")
    #expect(server.requests.last == "GET /results?q=hush")
    #expect(told() == ["control GET /results go", "screen /results 200"])
    await app.setPath([], of: app.tabs[0].layer).value
    server.on("GET /results?q=hush", "", status: 500)
    await tap("go")
    #expect(!"\(events)".contains("hush"))
    #expect(told() == ["screen /home 200", "control GET /results go", "failure GET /results 500"])
  }

  @Test func aFailedRequestIsToldAboutWithItsStatusIfItGotOne() async {
    _ = told()
    server.on("POST /save", "", status: 503)
    await tap("send")
    #expect(told() == ["control POST /save send", "failure POST /save 503"])
    server.isDown = true
    await tap("send")
    #expect(told() == ["control POST /save send", "failure POST /save"])
    server.isDown = false
    server.on("POST /save", "<oops")
    await tap("send")
    #expect(told() == ["control POST /save send", "failure /save 200"])
    await tap("lost")
    #expect(told() == ["control GET /lost lost", "failure GET /lost 404"])
  }

  // Not on the web, where the browser keeps the copies.

  @Test func aCopyIsToldAboutWithoutAStatus() async {
    server.on("GET /", "<app href=\"/home\"/>", headers: ["Cache-Control": "max-age=60"])
    server.on("GET /home", "<screen title=\"Home\"/>", headers: ["Cache-Control": "max-age=60"])
    app = newApp()
    await app.start()
    _ = told()
    app = newApp()
    await app.start()
    #expect(told() == ["screen /home"])
  }
}
