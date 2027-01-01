import Foundation
import Testing

@testable import HyperNative

/// "Where the user is" in docs/protocol.md. LocationTest.kt, location_test.dart and location.test.ts have the same tests.
@MainActor
final class LocationTests {
  let server = FakeServer()
  lazy var log = HeaderLog(server)
  var app: HyperApp!
  var answer = Location.granted(latitude: 52.3702157, longitude: 4.8951679, accuracy: 12.4)
  /// Whether each question was for the exact place.
  var asked: [Bool] = []
  var during: () async -> Void = {}

  init() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on(
      "GET /home",
      "<screen title=\"Home\"><form id=\"f\"><text-field name=\"q\" value=\"tea\"/></form><text id=\"shops\" get=\"/shops\" ask=\"location\" trigger=\"appear\" target=\"this\"/></screen>")
    server.on("GET /other", "<screen title=\"Other\"/>")
    server.on("POST /near", "")
    server.on("GET /shops", "<text>Here</text>")
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: log, inputs: ["text-field": { _ in "" }], catalogs: ["core/1"],
      cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true },
      locate: { [unowned self] isPrecise in
        asked.append(isPrecise)
        await during()
        return answer
      })
    await app.start()
  }

  func perform(_ xml: String) async { await app.perform(try! Element.parse(Data(xml.utf8)), on: app.visibleScreen!) }
  var sent: String? { log.headers.last?["Hyper-Location"] }

  @Test func thePlaceGoesAlongInAHeaderToAboutAKilometer() async {
    during = { [unowned self] in #expect(app.visibleScreen?.busy.count == 1) }
    await perform("<button post=\"/near\" ask=\"location\" submit=\"f\"/>")
    #expect(asked == [false])
    #expect(sent == "granted; latitude=52.37; longitude=4.90; accuracy=812")
    // Not in the address or the form.
    #expect(server.requests.last == "POST /near q=tea")
    #expect(app.visibleScreen?.busy.isEmpty == true)
    // Only that request has it.
    await perform("<button post=\"/near\"/>")
    #expect(sent == nil)
  }

  @Test func anAppCanAskForTheExactPlace() async {
    await perform("<button get=\"/shops\" target=\"#shops\" ask=\"precise-location\"/>")
    #expect(asked == [true])
    #expect(sent == "granted; latitude=52.370216; longitude=4.895168; accuracy=12")
    #expect(server.requests.last == "GET /shops")
  }

  @Test func theServerHearsThatTheUserRefusedOrThatTheDeviceCantTell() async {
    for (why, text) in [(Location.denied, "denied"), (.unavailable, "unavailable")] {
      answer = why
      await perform("<button post=\"/near\" ask=\"location\"/>")
      #expect(sent == text)
    }
  }

  @Test func nothingAsksButWhatTheUserDoes() async {
    let count = server.requests.count
    let screen = app.visibleScreen!
    await app.perform(screen.content!.first { $0.id == "shops" }!, on: screen)
    for trigger in ["appear", "every 5s", "after 5s"] {
      await perform("<text post=\"/near\" ask=\"location\" trigger=\"\(trigger)\"/>")
    }
    // The position would have to be in the address of the screen.
    await perform("<button get=\"/other\" ask=\"location\"/>")
    #expect(asked.isEmpty)
    #expect(server.requests.count == count)
  }

  @Test func nothingIsSentOnceTheScreenHasClosed() async {
    await perform("<button get=\"/other\"/>")
    during = { [unowned self] in await app.setPath([], of: app.single!).value }
    await perform("<button post=\"/near\" ask=\"location\"/>")
    #expect(asked == [false])
    #expect(!server.requests.contains("POST /near"))
  }

  @Test func anAppWithoutTheTextForTheQuestionCantTell() async {
    // The test runner has one of its own, and would ask.
    #expect(await Locator(info: [:]).locate(isPrecise: false) == .unavailable)
  }
}
