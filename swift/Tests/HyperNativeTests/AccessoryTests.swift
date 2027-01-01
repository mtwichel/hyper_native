import Foundation
import Testing

@testable import HyperNative

@MainActor
final class AccessoryTests {
  let server = FakeServer()
  let storage = MemoryStorage()
  var app: HyperApp!
  let player = "<player id=\"player\" song=\"Blue\" get=\"/playing\" open=\"sheet\"/>"

  init() async {
    server.on("GET /", shell())
    server.on(
      "GET /home",
      """
      <screen title="Home">
        <button id="play" post="/play"/><button id="next" post="/next"/><button id="stop" post="/stop"/>
        <button id="ask" post="/ask"/><button id="item" get="/item" open="push"/><button id="leave" post="/leave"/>
      </screen>
      """)
    server.on("GET /item", "<screen title=\"Item\"/>")
    server.on("GET /more", "<screen title=\"More\"/>")
    server.on("GET /playing", "<screen title=\"Playing\"><button id=\"pause\" post=\"/next\"/></screen>")
    server.on("POST /play", "<update target=\"#now\" swap=\"inner\">\(player)</update>")
    server.on("POST /next", "<update target=\"#player\" song=\"Green\"/>")
    server.on("POST /stop", "<update target=\"#now\" swap=\"inner\"/>")
    server.on(
      "POST /ask", "<update target=\"#now\" swap=\"inner\"><button id=\"cancel\" confirm=\"Sure?\" post=\"/lost\"/></update>")
    server.on("POST /leave", "<app href=\"/welcome\"/>")
    server.on("GET /welcome", "<screen title=\"Welcome\"/>")
    await start()
  }

  private func shell(_ inside: String = "") -> String {
    """
    <app>
      <tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/>
      <accessory id="now">\(inside)</accessory>
    </app>
    """
  }

  private func start() async {
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: ["core/1"],
      cache: ScreenCache(storage: storage), openExternally: { _ in true })
    await app.start()
  }

  private func tap(_ id: String) async {
    await app.tap(app.visibleScreen!.content!.first { $0.id == id }!, on: app.visibleScreen!)
  }
  private var shown: [Element] { app.accessory?.content?.children.drawn ?? [] }
  private var title: String { app.visibleScreen!.title }

  @Test func itIsFilledChangedAndEmptied() async {
    #expect(shown.isEmpty)
    await tap("play")
    #expect(shown.map { $0["song"] } == ["Blue"])
    await tap("next")
    #expect(shown.map { $0["song"] } == ["Green"])
    await tap("stop")
    #expect(shown.isEmpty)
  }

  @Test func itStaysTheSameThroughPushesAndChangesOfTab() async {
    await tap("play")
    let (screen, uid) = (app.accessory, shown[0].uid)
    await tap("item")
    #expect(title == "Item")
    await app.select(tab: "more").value
    #expect(title == "More")
    #expect(app.accessory === screen)
    #expect(shown.map(\.uid) == [uid])
  }

  @Test func whatItOpensBelongsToTheVisibleScreen() async {
    await tap("play")
    await app.select(tab: "more").value
    await app.tap(shown[0], on: app.accessory!)
    #expect(title == "Playing")
    #expect(app.tabs[1].layer.presented?.root.title == "Playing")
    #expect(app.tabs[0].layer.presented == nil)
    await tap("pause")
    #expect(shown.map { $0["song"] } == ["Green"])
  }

  @Test func itsQuestionsAndErrorsShowOnTheVisibleScreen() async {
    await tap("ask")
    await tap("item")
    await app.tap(shown[0], on: app.accessory!)
    let question = app.visibleScreen!.confirming!
    #expect(question.question?.title == "Sure?")
    #expect(!server.requests.contains("POST /lost"))
    await app.perform(question, on: app.visibleScreen!)
    #expect(server.requests.contains("POST /lost"))
    #expect(title == "Item")
    #expect(app.visibleScreen!.errorMessage != nil)
  }

  @Test func signingInOrOutClearsIt() async {
    await tap("play")
    await tap("leave")
    #expect(title == "Welcome")
    #expect(app.accessory == nil)
  }

  @Test func anotherAppShellHasAnotherOne() async {
    await tap("play")
    let old = app.accessory
    server.on("POST /leave", shell(player))
    await tap("leave")
    #expect(app.accessory !== old)
    #expect(shown.map { $0["song"] } == ["Blue"])
  }

  @Test func aNewerShellThanTheCopySaysWhatIsInIt() async {
    server.on("GET /", shell(player), headers: ["Cache-Control": "max-age=0, stale-while-revalidate=600"])
    await start()
    #expect(shown.map { $0["song"] } == ["Blue"])
    server.on("GET /", shell(player.replacingOccurrences(of: "Blue", with: "Red")))
    await start()
    #expect(shown.map { $0["song"] } == ["Red"])
  }
}
