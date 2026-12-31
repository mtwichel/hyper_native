import Foundation
import Testing

@testable import HyperNative

/// Remembers the headers of each request.
final class HeaderLog: Transport, @unchecked Sendable {
  let server: FakeServer
  var headers: [[String: String]] = []
  init(_ server: FakeServer) { self.server = server }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    headers.append(request.allHTTPHeaderFields ?? [:])
    return try await server.send(request)
  }
}

/// DeviceTest.kt and device_test.dart have the same tests.
@MainActor
final class DeviceTests {
  var device = Device(version: "2.1.0", build: "45", timeZone: "Europe/Paris", languages: ["fr-CA", "en"])
  let server = FakeServer()
  lazy var log = HeaderLog(server)
  let storage = MemoryStorage()

  func start() async -> HyperApp {
    let app = HyperApp(
      home: URL(string: "http://shop.test/")!, transport: log, inputs: [:], catalogs: ["core/1"],
      device: { [unowned self] in device }, cache: ScreenCache(storage: storage), openExternally: { _ in true })
    await app.start()
    return app
  }

  @Test func everyRequestSaysWhatItComesFrom() async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", "<screen title=\"Home\"/>")
    let app = await start()
    await app.perform(try! Element.parse(Data("<button post=\"/x\"/>".utf8)), on: app.visibleScreen!)
    #expect(log.headers.count == 3)
    for headers in log.headers {
      #expect(headers["Hyper-Client"] == "\(Device.platform); version=\"2.1.0\"; build=\"45\"")
      #expect(headers["Hyper-Time-Zone"] == "Europe/Paris")
      #expect(headers["Accept-Language"] == "fr-CA, en;q=0.9")
    }
  }

  @Test func nothingUnsafeGetsIntoAHeader() {
    #expect(Device(version: "1\"\n\\é", build: "").headers(platform: "ios") == ["Hyper-Client": "ios; version=\"1\""])
    #expect(Device.current.timeZone?.isEmpty == false)
  }

  @Test func aCopyForAnotherTimeZoneOrLanguageIsNotShown() async {
    server.on("GET /", "<app href=\"/home\"/>", headers: ["Cache-Control": "max-age=60"])
    server.on("GET /home", "<screen title=\"Home\"/>", headers: ["Cache-Control": "max-age=60"])
    _ = await start()
    _ = await start()
    #expect(server.requests.count == 2)
    device.timeZone = "Asia/Tokyo"
    var app = await start()
    #expect(server.requests.count == 4)
    device.languages = ["en"]
    app = await start()
    #expect(server.requests.count == 6)
    // Also while the app runs.
    device.timeZone = "Europe/Paris"
    await app.perform(try! Element.parse(Data("<item get=\"/home\"/>".utf8)), on: app.visibleScreen!)
    #expect(server.requests.count == 7)
  }
}
