import Foundation
import Testing

@testable import HyperNative

/// SignalTest.kt, signal_test.dart and signal.test.ts have the same tests.
@MainActor
final class SignalTests {
  let server = FakeServer()
  var given: [Signal] = []

  private func signal(_ headers: [String: String]) -> Signal? {
    Signal(HTTPURLResponse(url: URL(string: "http://shop.test/")!, statusCode: 200, httpVersion: nil, headerFields: headers)!)
  }

  @Test func anAnswerAsksForAHapticASoundBothOrNeither() {
    let both = signal(["Hyper-Haptic": "success", "Hyper-Sound": "paid"])
    #expect(both?.haptic == .success)
    #expect(both?.sound == "paid")
    #expect(signal(["Hyper-Haptic": "earthquake", "Hyper-Sound": "paid"])?.haptic == nil)
    #expect(signal(["Hyper-Haptic": "earthquake"]) == nil)
    #expect(signal([:]) == nil)
  }

  @Test func onlyTheAnswerToAControlCounts() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\"/>", headers: ["Hyper-Haptic": "error"])
    server.on("POST /pay", "", status: 204, headers: ["Hyper-Haptic": "warning", "Hyper-Sound": "paid"])
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: server, inputs: [:], catalogs: ["core/1"],
      cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true }, signal: { [unowned self] in given.append($0) })
    await app.start()
    #expect(given.isEmpty)
    await app.perform(try! Element.parse(Data("<button post=\"/pay\"/>".utf8)), on: app.visibleScreen!)
    #expect(given.map(\.haptic) == [.warning])
    #expect(given.map(\.sound) == ["paid"])
  }

  @Test func aSoundThatTheAppLacksDoesNothing() {
    let missing = URL(fileURLWithPath: "/nowhere.wav")
    let signals = Signals(sounds: ["missing": missing])
    for name in ["other", "missing"] { signals.give(signal(["Hyper-Sound": name, "Hyper-Haptic": "success"])!) }
  }
}
