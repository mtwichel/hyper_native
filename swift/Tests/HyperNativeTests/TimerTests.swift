import Foundation
import Testing

@testable import HyperNative

/// `trigger="after 20s"` in docs/protocol.md. TimerTest.kt, timer_test.dart and timers.test.ts have the same tests.
@MainActor
final class TimerTests {
  let server = FakeServer()
  var time = Date(timeIntervalSince1970: 1_000_000)
  var app: HyperApp!

  init() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\"><text id=\"t\" post=\"/late\" trigger=\"after 20s\">Soon</text></screen>")
    server.on("GET /other", "<screen title=\"Other\"/>")
    server.on("POST /late", "")
    server.on("POST /new", "<update target=\"#t\"><text id=\"t\" post=\"/late\" trigger=\"after 20s\">New</text></update>")
    server.on("POST /gone", "<update target=\"#t\" swap=\"delete\"/>")
    app = HyperAppTests.app(server, cache: ScreenCache(storage: MemoryStorage()) { [unowned self] in time })
    app.components = ["known"]
    await app.start()
  }

  var screen: Screen { app.visibleScreen! }
  var posts: [String] { server.requests.filter { $0.hasPrefix("POST") } }
  func later(_ seconds: Double) { time += seconds }
  func due() async { await app.runDue(on: screen) }
  func perform(_ xml: String) async { await app.perform(try! Element.parse(Data(xml.utf8)), on: screen) }

  @Test func itFiresOnceThatLongAfterItArrived() async {
    #expect(app.untilDue(on: screen) == 20)
    later(19)
    await due()
    #expect(posts.isEmpty)
    #expect(app.untilDue(on: screen) == 1)
    later(1)
    await due()
    await due()
    #expect(posts == ["POST /late"])
    #expect(app.untilDue(on: screen) == nil)
  }

  @Test func aNewElementWithTheSameIdStartsAgain() async {
    later(15)
    await perform("<button post=\"/new\"/>")
    later(15)
    await due()
    #expect(posts == ["POST /new"])
    later(5)
    await due()
    #expect(posts == ["POST /new", "POST /late"])
  }

  @Test func oneThatHasGoneDoesNothing() async {
    await perform("<button post=\"/gone\"/>")
    #expect(app.untilDue(on: screen) == nil)
    later(30)
    await due()
    #expect(posts == ["POST /gone"])
  }

  @Test func oneOnAClosedScreenDoesNothingAndOneUnderAnotherScreenWaits() async {
    let home = screen
    await perform("<button get=\"/other\"/>")
    later(30)
    #expect(app.untilDue(on: home) == nil)
    await app.runDue(on: home)
    #expect(posts.isEmpty)
    await app.setPath([], of: app.single!).value
    #expect(app.untilDue(on: home) == 0)
    await due()
    #expect(posts == ["POST /late"])

    server.on("GET /other", "<screen title=\"Other\"><text post=\"/late\" trigger=\"after 20s\"/></screen>")
    await perform("<button get=\"/other\"/>")
    let other = screen
    await app.setPath([], of: app.single!).value
    later(30)
    await app.runDue(on: other)
    #expect(posts.count == 1)
  }

  @Test func aFallbackCountsOnlyWhereItIsDrawn() async {
    server.on(
      "GET /other",
      "<screen><known><fallback><text post=\"/a\" trigger=\"after 5s\"/></fallback></known><odd><fallback><text post=\"/b\" trigger=\"after 5s\"/></fallback></odd></screen>")
    await perform("<button get=\"/other\"/>")
    later(5)
    await due()
    #expect(posts == ["POST /b"])
  }

  @Test func theWordsOfTheTrigger() throws {
    func element(_ trigger: String) throws -> Element {
      try Element.parse(Data("<text get=\"/a\" trigger=\"\(trigger)\"/>".utf8))
    }
    #expect(try element("after 20s").trigger == .after(seconds: 20))
    #expect(try !element("after 1.5s").isTappable)
    for odd in ["after", "after 20", "after 0.1s", "after -5s", "after infs"] { #expect(try element(odd).trigger == nil) }
  }

  @Test func aCountdownSendsItsRequestOnceAtZero() async {
    server.on("GET /other", "<screen><countdown id=\"c\" seconds=\"90\" post=\"/late\"/></screen>")
    server.on("POST /more", "<update target=\"#c\" seconds=\"120\"/>")
    await perform("<button get=\"/other\"/>")
    let countdown = screen.content!.first { $0.tag == "countdown" }!
    #expect(!countdown.isTappable)
    later(60)
    #expect(TimeLeft(screen.timers[countdown.uid]!.at.timeIntervalSince(time)).seconds == 30)
    // More time from the server.
    await perform("<button post=\"/more\"/>")
    later(119)
    await due()
    #expect(posts == ["POST /more"])
    // Also if the app was away far longer.
    later(5000)
    #expect(TimeLeft(screen.timers[countdown.uid]!.at.timeIntervalSince(time)).seconds == 0)
    await due()
    await due()
    #expect(posts == ["POST /more", "POST /late"])
  }

  @Test func theWordsOfACountdown() throws {
    let times = [-3, 0, 0.4, 1, 59.2, 90, 3723].map { TimeLeft($0) }
    #expect(times.map(\.clock) == ["0:00", "0:00", "0:01", "0:01", "1:00", "1:30", "1:02:03"])
    #expect(
      times.map { $0.spoken(Words()) } == [
        "0 seconds", "0 seconds", "1 second", "1 second", "1 minute", "1 minute 30 seconds", "1 hour 2 minutes",
      ])
    for odd in ["", "soon", "-1", "nan"] {
      #expect(try Element.parse(Data("<countdown seconds=\"\(odd)\"/>".utf8)).delay == nil)
    }
  }
}
