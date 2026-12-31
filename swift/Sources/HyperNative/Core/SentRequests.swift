import Foundation
import Observation

/// What the controls in a `HyperPreview` would have sent, in order.
@MainActor @Observable
public final class SentRequests {
  /// Such as `GET /menu?page=2` and `POST /bag size=large&milk=oat`. A form with files has only its address.
  public internal(set) var requests: [String] = []

  public init() {}

  func add(_ request: URLRequest) {
    guard let method = request.httpMethod, let url = request.url else { return }
    var text = "\(method) \(url.path())" + (url.query().map { "?\($0)" } ?? "")
    if request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded", let body = request.httpBody, !body.isEmpty {
      text += " " + String(decoding: body, as: UTF8.self)
    }
    requests.append(text)
  }
}

/// Answers every request with nothing, which changes nothing.
struct NoServer: Transport {
  let sent: SentRequests

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    await sent.add(request)
    guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)
    else { throw URLError(.badURL) }
    return (Data(), response)
  }
}

struct NoStorage: CacheStorage {
  func read(_ file: String) async -> Data? { nil }
  func write(_ file: String, _ data: Data) {}
  func delete(_ files: [String]) {}
  func keepOnly(_ files: Set<String>) {}
}
