import Foundation
import Testing

@testable import HyperNative

/// Keeps what the system would.
@MainActor
final class FakeReminders: ReminderCenter {
  var permission = ReminderPermission.granted
  var asked = 0
  var set: [Reminder] = []
  var during: () async -> Void = {}

  func allow() async -> ReminderPermission {
    asked += 1
    await during()
    return permission
  }
  func set(_ reminder: Reminder) async {
    remove(reminder.id)
    set.append(reminder)
  }
  func remove(_ id: String) { set.removeAll { $0.id == id } }
  func removeAll() { set = [] }
}

/// "Reminders" in docs/protocol.md. ReminderTest.kt and reminder_test.dart have the same tests.
@MainActor
final class ReminderTests {
  let server = FakeServer()
  lazy var log = HeaderLog(server)
  let reminders = FakeReminders()
  let storage = MemoryStorage()
  var time = ISO8601DateFormatter().date(from: "2027-05-03T12:00:00Z")!
  var app: HyperApp!

  init() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\"/>")
    server.on("GET /other", "<screen title=\"Other\"/>")
    server.on("POST /remind", "")
    await start()
  }

  func start(canRemind: Bool = true) async {
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: log, inputs: [:], catalogs: ["core/1"],
      cache: ScreenCache(storage: storage) { [unowned self] in time }, openExternally: { _ in true },
      reminders: canRemind ? reminders : nil)
    await app.start()
  }

  func perform(_ xml: String) async { await app.perform(try! Element.parse(Data(xml.utf8)), on: app.visibleScreen!) }
  func remind(_ id: String = "match-7", at: String = "2027-05-03T18:40:00.000Z", title: String = "Kick-off") async {
    await perform(
      "<button post=\"/remind\" remind=\"\(id)\" remind-at=\"\(at)\" remind-title=\"\(title)\" remind-message=\"Soon\" remind-open=\"/matches/7\"/>")
  }
  var sent: String? { log.headers.last?["Hyper-Reminder"] }

  @Test func aControlSetsAReminderAndTheServerHears() async {
    #expect(reminders.asked == 0)
    await remind()
    #expect(sent == "granted")
    #expect(reminders.set.map(\.id) == ["match-7"])
    let reminder = reminders.set[0]
    #expect(reminder.at.timeIntervalSince(time) == 6 * 3600 + 40 * 60)
    #expect([reminder.title, reminder.message, reminder.link] == ["Kick-off", "Soon", "http://shop.test/matches/7"])
    #expect(app.visibleScreen?.busy.isEmpty == true)
  }

  @Test func theSameIdReplacesAndAnotherControlRemoves() async {
    await remind()
    await remind(title: "Later")
    await remind("match-8", at: "2027-05-03T20:40:00+02:00")
    #expect(reminders.set.map(\.title) == ["Later", "Kick-off"])
    await perform("<button post=\"/remind\" forget=\"match-7\"/>")
    #expect(sent == nil)
    #expect(reminders.set.map(\.id) == ["match-8"])
  }

  @Test func theServerHearsThatTheUserRefused() async {
    reminders.permission = .denied
    await remind()
    #expect(sent == "denied")
    #expect(reminders.set.isEmpty)
  }

  @Test func whatMakesNoSenseIsUnavailableAndAsksNothing() async {
    for at in ["2027-05-03T11:59:59Z", "2027-05-03T18:40:00", "tomorrow", ""] {
      await remind(at: at)
      #expect(sent == "unavailable")
    }
    await remind(title: "")
    #expect(sent == "unavailable")
    #expect(reminders.asked == 0 && reminders.set.isEmpty)
  }

  @Test func anAppWithoutRemindersSaysSo() async {
    #expect(log.headers.allSatisfy { $0["Hyper-Client"]!.hasSuffix("; reminders") })
    await start(canRemind: false)
    await remind()
    #expect(log.headers.last?["Hyper-Client"]?.contains("reminders") == false)
    #expect(sent == "unavailable")
  }

  @Test func nothingIsSetIfTheServerRefuses() async {
    server.on("POST /remind", "", status: 409, headers: ["Nav-Message": "Full"])
    await remind()
    #expect(sent == "granted" && reminders.set.isEmpty)
    reminders.set = [Reminder(try! Element.parse(Data("<b remind=\"a\" remind-at=\"2028-01-01T00:00:00Z\" remind-title=\"A\"/>".utf8)), from: app.home, now: time)!]
    await perform("<button post=\"/remind\" forget=\"a\"/>")
    #expect(reminders.set.count == 1)
  }

  @Test func onlyTheUserSetsOne() async {
    let count = server.requests.count
    for trigger in ["appear", "every 5s", "after 5s"] {
      await perform(
        "<text post=\"/remind\" trigger=\"\(trigger)\" remind=\"a\" remind-at=\"2028-01-01T00:00:00Z\" remind-title=\"A\"/>")
    }
    await perform("<button get=\"/other\" remind=\"a\" remind-at=\"2028-01-01T00:00:00Z\" remind-title=\"A\"/>")
    #expect(reminders.asked == 0 && server.requests.count == count)
  }

  @Test func signingOutRemovesAll() async {
    await remind()
    server.on("POST /sign-out", "<app href=\"/other\"/>")
    await perform("<button post=\"/sign-out\"/>")
    #expect(app.visibleScreen?.title == "Other")
    #expect(reminders.set.isEmpty)
  }

  @Test func a401AtTheStartRemovesAll() async {
    await remind()
    await start()
    #expect(reminders.set.count == 1)
    server.on("GET /", "<app href=\"/other\"/>", status: 401)
    await start()
    #expect(reminders.set.isEmpty)
  }

  @Test func noneIsSetForSomeoneWhoHasSignedOutMeanwhile() async {
    server.on("POST /sign-out", "<app href=\"/other\"/>")
    server.during("POST /remind") { [unowned self] in await perform("<button post=\"/sign-out\"/>") }
    await remind()
    #expect(server.requests.contains("POST /sign-out"))
    #expect(reminders.set.isEmpty)
  }
}
