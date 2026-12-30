import Foundation
import Network
import Testing

@testable import HyperNative

/// Answers real requests, one per connection.
private final class LocalServer: @unchecked Sendable {
  private let listener = try! NWListener(using: .tcp, on: .any)
  private let queue = DispatchQueue(label: "server")
  private var log: [String] = []

  var requests: [String] { queue.sync { log } }
  var port: UInt16 { listener.port!.rawValue }

  func start() async {
    listener.newConnectionHandler = { [self] connection in
      connection.start(queue: queue)
      read(connection, Data())
    }
    await withCheckedContinuation { ready in
      listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
      listener.start(queue: queue)
    }
  }

  func stop() { listener.cancel() }

  private func read(_ connection: NWConnection, _ data: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] more, _, isDone, _ in
      let data = data + (more ?? Data())
      let parts = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n\r\n")
      let lines = parts[0].components(separatedBy: "\r\n")
      func header(_ name: String) -> String? {
        lines.first { $0.lowercased().hasPrefix(name + ":") }.map { String($0.dropFirst(name.count + 2)) }
      }
      guard parts.count > 1, parts[1].utf8.count >= Int(header("content-length") ?? "0")! else {
        if !isDone { read(connection, data) }
        return
      }
      let request = lines[0].components(separatedBy: " ")
      log.append(
        "\(request[0]) \(request[1]) \(parts[1]) [\(header("cookie") ?? "")] [\(header("authorization") ?? "")]")
      let answer =
        switch request[1] {
        case "/in": "303 See Other\r\nLocation: /me\r\nSet-Cookie: a=1; Path=/; Max-Age=60\r\nSet-Cookie: a=2; Path=/"
        case "/moved": "307 Moved\r\nLocation: http://127.0.0.1:\(port)/me"
        case "/away": "302 Found\r\nLocation: http://localhost:\(port)/stolen"
        default: "200 OK"
        }
      let response = "HTTP/1.1 \(answer)\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
      connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
  }
}

/// Against a real server. The same as in HttpTransportTest.kt and http_transport_test.dart.
@Suite(.serialized) struct HTTPTransportTests {
  private let transport = HTTPTransport(cookies: CookieJar())

  private func send(_ method: String, _ url: String, _ body: String? = nil) async throws -> HTTPURLResponse {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    request.setValue("Bearer t", forHTTPHeaderField: "Authorization")
    request.httpBody = body.map { Data($0.utf8) }
    return try await transport.send(request).1
  }

  @Test func aRedirectKeepsItsCookiesAndTheToken() async throws {
    let server = LocalServer()
    await server.start()
    let base = "http://127.0.0.1:\(server.port)"
    defer { server.stop() }
    let response = try await send("POST", base + "/in", "name=x")
    #expect(response.url?.absoluteString == base + "/me")
    #expect(server.requests == ["POST /in name=x [] [Bearer t]", "GET /me  [a=2] [Bearer t]"])
    _ = try await send("PUT", base + "/moved", "b=1")
    #expect(server.requests.last == "PUT /me b=1 [a=2] [Bearer t]")
  }

  @Test func anotherServerIsNeverAsked() async throws {
    let server = LocalServer()
    await server.start()
    defer { server.stop() }
    await #expect(throws: URLError.self) { try await send("GET", "http://127.0.0.1:\(server.port)/away") }
    #expect(server.requests.count == 1)
  }

  @Test func itTellsHowMuchOfAFileHasBeenSent() async throws {
    let server = LocalServer()
    await server.start()
    defer { server.stop() }
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)/me")!)
    request.httpMethod = "POST"
    request.httpBody = Data(repeating: 97, count: 300_000)
    let (parts, progress) = AsyncStream.makeStream(of: Double.self)
    _ = try await transport.send(request) { progress.yield($0) }
    progress.finish()
    var last = 0.0
    for await part in parts { last = part }
    #expect(last == 1)
  }
}
