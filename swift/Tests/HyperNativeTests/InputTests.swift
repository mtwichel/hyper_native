import Foundation
import Testing

@testable import HyperNative

@MainActor
struct InputTests {
  let server = FakeServer()
  let app: HyperApp

  init() {
    app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server,
      inputs: Dictionary(uniqueKeysWithValues: ["text-field", "date-field", "multi-picker"].map { ($0, { @Sendable _ in "" }) }),
      catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
  }

  /// Opens a screen with these inputs, and returns it.
  func open(_ inputs: String) async throws -> Screen {
    server.on("GET /", "<app href=\"/form\"/>")
    server.on("GET /form", "<screen title=\"Form\"><form id=\"f\" post=\"/send\">\(inputs)</form><button submit=\"f\"/></screen>")
    server.on("POST /send", "", status: 204)
    await app.start()
    return try #require(app.visibleScreen)
  }

  func input(_ screen: Screen) throws -> Element { try #require(screen.content?.first { $0["name"] != nil }) }

  func send(_ screen: Screen) async throws -> String? {
    await app.tap(try #require(screen.content?.first { $0.tag == "button" }), on: screen)
    return server.requests.last
  }

  @Test func maximumLength() {
    #expect("abcd".limited(to: nil, after: "") == "abcd")
    #expect("abcd".limited(to: 3, after: "") == "abc")
    #expect("xabc".limited(to: 3, after: "abc") == "abc")
    #expect("abcd".limited(to: 3, after: "abcde") == "abcd")
    #expect("ab\u{1F600}".limited(to: 3, after: "") == "ab")
  }

  @Test func localDatesAndTimes() throws {
    let samples: [(DateKind, String, String)] = [
      (.date, "2028-02-29", "2028-02-29"), (.time, "08:05:30", "08:05"), (.datetime, "2027-01-10T18:00", "2027-01-10T18:00"),
    ]
    for (kind, text, expected) in samples { #expect(kind.format(try #require(kind.parse(text))) == expected) }
    for text in ["2027-02-30", "10/01/2027", "", "2027-01-10T18:00", nil] { #expect(DateKind.date.parse(text) == nil) }
    #expect(DateKind.time.parse("24:00") == nil)
    #expect(DateKind(name: "nope") == .date)
  }

  @Test func nowIsTheUsersClockWithinTheLimits() throws {
    let clock = try #require(DateKind.datetime.parse("2027-01-10T23:30"))
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    func now(_ kind: DateKind, max: String? = nil) -> String {
      kind.now(in: kind.range(min: nil, max: max), clock: clock, timeZone: tokyo)
    }
    #expect(now(.datetime) == "2027-01-11T08:30")
    #expect(now(.date) == "2027-01-11")
    #expect(now(.time, max: "07:00") == "07:00")
  }

  @Test func suggestionsFromTheMarkup() async throws {
    let field = try input(await open("<text-field name=\"r\"><option value=\"dark\" label=\"Dark roast\"/><option value=\"Light\"/></text-field>"))
    #expect(field.suggestions(for: "ROAST").map(\.value) == ["dark"])
    #expect(field.suggestions(for: "li").map(\.label) == ["Light"])
    #expect(field.suggestions(for: " ").isEmpty)
  }

  @Test func suggestionsFromTheServer() async throws {
    server.on("GET /cities?city=par", "<response><option value=\"Paris\"/><option value=\"Lutetia\"/></response>")
    server.on("GET /cities?city=parx", "<response/>")
    let screen = try await open("<text-field name=\"city\" get=\"/cities\" target=\"this\" swap=\"inner\"/>")
    app.enter("par", into: try input(screen), on: screen)
    try await Task.sleep(for: .milliseconds(50))
    #expect(try input(screen).suggestions(for: "par").map(\.value) == ["Paris", "Lutetia"])
    let count = server.requests.count
    app.choose(Option(value: "Paris", label: "Paris"), for: try input(screen), on: screen)
    try await Task.sleep(for: .milliseconds(50))
    #expect(app.value(of: try input(screen), on: screen) == "Paris")
    #expect(server.requests.count == count)
    app.enter("parx", into: try input(screen), on: screen)
    try await Task.sleep(for: .milliseconds(50))
    #expect(try input(screen).options.isEmpty)
    #expect(try await send(screen) == "POST /send city=parx")
  }

  @Test func severalChoices() async throws {
    let screen = try await open("<multi-picker name=\"x\" value=\"oat&#10;soy\" custom=\"true\"><option value=\"oat\" label=\"Oat milk\"/></multi-picker>")
    #expect(try await send(screen) == "POST /send x=oat&x=soy")
    #expect(try input(screen).customValue(" Sugar ", chosen: ["oat"]) == "Sugar")
    #expect(try input(screen).customValue("oat MILK", chosen: []) == nil)
    #expect(try input(screen).customValue("sugar", chosen: ["Sugar"]) == nil)
    app.enter("", into: try input(screen), on: screen)
    #expect(try await send(screen) == "POST /send")
  }

  @Test func aPhoneNumberIsSentInOneForm() async throws {
    let screen = try await open("<text-field name=\"p\" kind=\"phone\" country=\"GB\" value=\"020 7946 0958\"/>")
    #expect(try await send(screen) == "POST /send p=%2B442079460958")
    app.enter("+1 212 555 0123", into: try input(screen), on: screen)
    #expect(app.value(of: try input(screen), on: screen) == "+12125550123")
    #expect(try await send(screen) == "POST /send p=%2B12125550123")
  }
}
