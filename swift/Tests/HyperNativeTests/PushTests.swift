import Foundation
import Testing

@testable import HyperNative

/// "Notifications" in docs/protocol.md. PushTest.kt, push_test.dart and push.test.ts have the same tests.
@MainActor
final class PushTests {
  let server = FakeServer()
  lazy var log = HeaderLog(server)
  lazy var app = newApp()
  /// What the push service has given, and what the user would answer.
  var token: String?
  var answer: String? = "abc"
  var asked = 0

  init() {
    server.on("GET /", "<app href=\"/home\" push=\"/devices\"/>")
    server.on("GET /home", "<screen title=\"Home\"><text id=\"state\" tone=\"secondary\"/></screen>")
    server.on("POST /devices", "<update target=\"#state\" tone=\"success\"/>")
  }

  func newApp(canPush: Bool = true) -> HyperApp {
    let push: PushToken = { [unowned self] mayAsk in
      if mayAsk {
        asked += 1
        token = answer
      }
      return token
    }
    return HyperApp(
      home: URL(string: "http://shop.test/")!, transport: log, inputs: [:], catalogs: ["core/1"],
      push: canPush ? push : nil, cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
  }
  func perform(_ xml: String) async {
    await app.perform(try! Element.parse(Data(xml.utf8)), on: app.visibleScreen!)
  }
  func settled() async { try? await Task.sleep(for: .milliseconds(20)) }
  var posts: [String] { server.requests.filter { $0.hasPrefix("POST") } }

  @Test func aControlAsksAndTheServerGetsTheToken() async {
    await app.start()
    await settled()
    #expect(asked == 0 && posts.isEmpty)
    await perform("<button ask=\"push\"/>")
    #expect(asked == 1)
    #expect(posts == ["POST /devices token=abc&permission=granted"])
    #expect(app.visibleScreen?.content?.first { $0.id == "state" }?["tone"] == "success")
    #expect(app.visibleScreen?.busy.isEmpty == true)
    #expect(try! Element.parse(Data("<button ask=\"push\"/>".utf8)).isTappable)
  }

  @Test func theServerHearsThatTheUserRefused() async {
    answer = nil
    await app.start()
    await perform("<button ask=\"push\"/>")
    #expect(posts == ["POST /devices permission=denied"])
  }

  @Test func aResponseCanAsk() async {
    server.on("POST /orders", "", headers: ["Hyper-Ask": "push", "Nav-Open": "push /home"])
    await app.start()
    await perform("<button post=\"/orders\"/>")
    #expect(asked == 1)
    #expect(server.requests.dropFirst(2) == ["POST /orders", "GET /home", "POST /devices token=abc&permission=granted"])
  }

  @Test func aTokenIsSentAtTheStartAndAgainWhenItChanges() async {
    token = "abc"
    let controller = HyperController()
    controller.attach(app)
    await app.start()
    await settled()
    controller.pushTokenChanged()
    await settled()
    #expect(posts == ["POST /devices token=abc&permission=granted"])
    token = "def"
    controller.pushTokenChanged()
    await settled()
    #expect(posts.last == "POST /devices token=def&permission=granted")
    // The user has turned them off in the settings.
    token = nil
    await app.comeBack(after: .seconds(1))
    await settled()
    #expect(posts.last == "POST /devices token=def&permission=denied")
    #expect(asked == 0 && posts.count == 3)
  }

  @Test func whatDidNotArriveIsSentAgain() async {
    token = "abc"
    server.on("POST /devices", "", status: 503)
    await app.start()
    await settled()
    #expect(app.visibleScreen?.errorMessage == nil)
    await app.comeBack(after: .seconds(1))
    await settled()
    #expect(posts.count == 2)
    // Whoever asked has to know.
    await perform("<button ask=\"push\"/>")
    #expect(app.visibleScreen?.errorMessage != nil)
  }

  @Test func signingOutTellsTheServerWhichDeviceToForget() async {
    token = "abc"
    await app.start()
    await settled()
    server.on("POST /sign-out", "<app href=\"/home\"/>")
    await perform("<button post=\"/sign-out\"/>")
    #expect(log.headers.dropLast().last?["Hyper-Push-Token"] == "abc")
    await perform("<button post=\"/other\"/>")
    #expect(log.headers.last?["Hyper-Push-Token"] == nil)
    await settled()
    #expect(posts.filter { $0.contains("devices") }.count == 1)
    // Someone else signs in.
    server.on("POST /sign-in", "<app href=\"/home\" push=\"/devices\"/>")
    await perform("<button post=\"/sign-in\"/>")
    await settled()
    #expect(posts.filter { $0.contains("devices") }.count == 2)
  }

  @Test func onlyAnAppWithAPushFunctionSaysThatItCan() async {
    await app.start()
    #expect(log.headers.first?["Hyper-Client"] == "\(Device.platform); push")
    app = newApp(canPush: false)
    await app.start()
    await perform("<button ask=\"push\"/>")
    #expect(log.headers.last?["Hyper-Client"] == Device.platform)
    #expect(posts.isEmpty)
  }
}
