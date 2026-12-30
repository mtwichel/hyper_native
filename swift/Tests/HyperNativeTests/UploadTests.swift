import Foundation
import Network
import Testing

@testable import HyperNative

/// The same rules as uploads.test.ts, UploadTest.kt and uploads_test.dart.
@MainActor
final class UploadTests {
  let server = FakeServer()
  var app: HyperApp!
  var uploads: [URLRequest] = []
  var status = 200
  var during: () async -> Void = {}

  func form(_ field: String = "") -> String {
    """
    <screen title="Home"><button id="cancel" close="sheet"/><form id="f" post="/send"><text-field id="note" name="note" value="hi"/>
    <file-field id="photo" name="photo" upload="/uploads" \(field)/></form><button id="send" submit="f"/></screen>
    """
  }

  func start(_ home: String? = nil) async {
    server.on("GET /", "<app href=\"/home\"/>")
    server.on("GET /home", home ?? form())
    server.on("POST /send", "", status: 204)
    app = HyperApp(
      home: URL(string: "https://shop.test/")!, transport: server,
      inputs: ["text-field": { _ in "" }, "file-field": { _ in "" }], catalogs: ["core/1"], token: { _ in "secret" },
      cache: ScreenCache(storage: MemoryStorage()),
      uploader: { [unowned self] request, _, onProgress in
        onProgress(0.5)
        return await self.receive(request)
      }, openExternally: { _ in true })
    await app.start()
  }

  func receive(_ request: URLRequest) async -> Int {
    uploads.append(request)
    await during()
    return status
  }

  let answer = """
    <upload url="https://storage.test/8f2?s=1" ref="photos/8f2"><header name="X-Kind" value="photo"/>
    <header name="authorization" value="Bearer secret"/><header name="Cookie" value="a=1"/></upload>
    """

  var visible: Screen { app.visibleScreen! }
  func find(_ id: String) throws -> Element { try #require(visible.content?.first { $0.id == id }) }
  func tap(_ id: String) async throws { await app.tap(try find(id), on: visible) }
  func pick() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("abc".utf8).write(to: url)
    app.pick(PickedFile(name: "a.png", type: "image/png", size: 3, url: url), for: try find("photo"), on: visible)
  }
  let asked = "POST /uploads name=a.png&type=image%2Fpng&size=3"
  let sent = "POST /send note=hi&photo=photos%2F8f2"
  let failure = "The file could not be uploaded. Please try again."

  @Test func aFileGoesToTheStorageServiceAndTheFormGetsItsNameThere() async throws {
    server.on("POST /uploads", answer)
    await start()
    try pick()
    let photo = try find("photo").uid
    var progress: Double?
    during = { [unowned self] in
      try? await Task.sleep(for: .milliseconds(20))
      progress = visible.progress[photo]
    }
    try await tap("send")
    #expect(server.requests.dropFirst(2) == [asked, sent])
    #expect(server.tokens.last == "Bearer secret")
    #expect(uploads.first?.url?.absoluteString == "https://storage.test/8f2?s=1")
    #expect(uploads.first?.httpMethod == "PUT")
    #expect(progress == 0.5)
  }

  @Test func theStorageServiceNeverGetsACookieOrAToken() async throws {
    server.on("POST /uploads", answer)
    await start()
    try pick()
    try await tap("send")
    #expect(uploads.first?.allHTTPHeaderFields == ["X-Kind": "photo", "Content-Type": "image/png"])
  }

  @Test func aFailedUploadKeepsTheFormAndCanBeTriedAgain() async throws {
    server.on("POST /uploads", answer)
    await start()
    try pick()
    status = 403
    try await tap("send")
    #expect(visible.errorMessage == failure)
    #expect(server.requests.last == asked)
    #expect(app.value(of: try find("photo"), on: visible) == "a.png")
    status = 200
    server.on("POST /send", form("error=\"Blurred\""), status: 422)
    try await tap("send")
    #expect(uploads.count == 2)
    // The file has arrived, whatever is wrong with the form.
    server.on("POST /send", "", status: 204)
    try await tap("send")
    #expect(uploads.count == 2)
    #expect(server.requests.last == sent)
    // Once it is saved, the name may no longer be good.
    try await tap("send")
    #expect(uploads.count == 3)
  }

  @Test func theServerCanRefuseAnUploadWithTheForm() async throws {
    server.on("POST /uploads", form("error=\"Too many\""), status: 422)
    await start()
    try pick()
    try await tap("send")
    #expect(try find("photo")["error"] == "Too many")
    #expect(visible.files.count == 1)
    #expect(uploads.isEmpty && server.requests.last == asked)
  }

  @Test func anUploadThatIsNotSecureIsRefused() async throws {
    server.on("POST /uploads", "<upload url=\"http://storage.test/8f2\" ref=\"8f2\"/>")
    await start()
    try pick()
    try await tap("send")
    #expect(uploads.isEmpty)
    #expect(visible.errorMessage == failure)
  }

  @Test func nothingIsSentIfTheScreenClosesDuringTheUploadOrForNoFile() async throws {
    server.on("POST /uploads", answer)
    server.on("GET /edit", form())
    await start("<screen title=\"Home\"><button id=\"edit\" get=\"/edit\" open=\"sheet\"/></screen>")
    try await tap("edit")
    try await tap("send")
    #expect(server.requests.last == "POST /send note=hi")
    try pick()
    during = { [unowned self] in try? await tap("cancel") }
    try await tap("send")
    #expect(server.requests.last == asked)
  }

  @Test func theRequestItselfHasTheFileAndNoCookies() async throws {
    let listener = try NWListener(using: .tcp, on: .any)
    defer { listener.cancel() }
    let (requests, received) = AsyncStream.makeStream(of: String.self)
    listener.newConnectionHandler = { connection in
      connection.start(queue: .global())
      @Sendable func read(_ data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { more, _, isDone, _ in
          let data = data + (more ?? Data())
          let text = String(decoding: data, as: UTF8.self)
          guard text.hasSuffix("\r\n\r\nabc") else { return isDone ? () : read(data) }
          received.yield(text)
          let answer = Data("HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
          connection.send(content: answer, completion: .contentProcessed { _ in connection.cancel() })
        }
      }
      read(Data())
    }
    await withCheckedContinuation { ready in
      listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
      listener.start(queue: .global())
    }
    let address = "http://127.0.0.1:\(listener.port!.rawValue)/8f2"
    // Even one that the whole app shares.
    let cookie = HTTPCookie(properties: [.name: "session", .value: "1", .domain: "127.0.0.1", .path: "/"])!
    HTTPCookieStorage.shared.setCookie(cookie)
    defer { HTTPCookieStorage.shared.deleteCookie(cookie) }
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("abc".utf8).write(to: file)
    let root = try Element.parse(Data("<upload url=\"\(address)\" ref=\"8f2\"/>".utf8))
    let request = try URLRequest(upload: root, from: URL(string: "http://shop.test/")!, type: "image/png")
    #expect(try await uploadFile(request, PickedFile(name: "a.png", type: "image/png", size: 3, url: file)) { _ in } == 201)
    var requestsLeft = requests.makeAsyncIterator()
    let got = await requestsLeft.next()?.lowercased() ?? ""
    #expect(got.hasPrefix("put /8f2 "))
    #expect(!got.contains("cookie:") && !got.contains("authorization:") && !got.contains("hyper-"))
  }
}
