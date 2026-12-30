import Foundation

/// How requests reach the server. Tests replace it.
public protocol Transport: Sendable {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
  /// The same, and tells how much of the body has been sent, from 0 to 1. Nil when there are no files.
  func send(_ request: URLRequest, onProgress: (@Sendable (Double) -> Void)?) async throws -> (Data, HTTPURLResponse)
}

extension Transport {
  public func send(
    _ request: URLRequest, onProgress: (@Sendable (Double) -> Void)?
  ) async throws -> (Data, HTTPURLResponse) {
    try await send(request)
  }
}

/// Sends real requests, and keeps cookies in a `CookieJar`.
public struct HTTPTransport: Transport {
  private let session: URLSession
  private let cookies: CookieJar

  public init(cookies: CookieJar = .shared) {
    self.cookies = cookies
    // `ScreenCache` does this, with rules of its own.
    let configuration = URLSessionConfiguration.default
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 20
    session = URLSession(configuration: configuration)
  }

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    try await send(request, onProgress: nil)
  }

  public func send(
    _ request: URLRequest, onProgress: (@Sendable (Double) -> Void)?
  ) async throws -> (Data, HTTPURLResponse) {
    var first = request
    first.setValue(request.url.flatMap(cookies.header), forHTTPHeaderField: "Cookie")
    let (data, response) = try await session.data(for: first, delegate: Redirects(request, cookies, onProgress))
    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    cookies.store(response)
    // One that was refused.
    if [301, 302, 303, 307, 308].contains(response.statusCode) { throw URLError(.badServerResponse) }
    return (data, response)
  }
}

/// Follows redirects on the same server only. Each step may set cookies, and `URLSession` drops the token.
private final class Redirects: NSObject, URLSessionTaskDelegate {
  private let origin: URL?
  private let authorization: String?
  private let cookies: CookieJar
  private let onProgress: (@Sendable (Double) -> Void)?

  init(_ request: URLRequest, _ cookies: CookieJar, _ onProgress: (@Sendable (Double) -> Void)?) {
    self.cookies = cookies
    self.onProgress = onProgress
    origin = request.url
    authorization = request.value(forHTTPHeaderField: "Authorization")
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
    totalBytesExpectedToSend total: Int64
  ) {
    if total > 0 { onProgress?(Double(totalBytesSent) / Double(total)) }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    guard let origin, let url = request.url, url.hasSameOrigin(as: origin) else { return nil }
    cookies.store(response)
    var request = request
    request.setValue(cookies.header(for: url), forHTTPHeaderField: "Cookie")
    request.setValue(authorization, forHTTPHeaderField: "Authorization")
    return request
  }
}

extension URL {
  /// Another origin is another server, which must not get this one's cookies and tokens.
  func hasSameOrigin(as other: URL) -> Bool {
    func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
    return scheme?.lowercased() == other.scheme?.lowercased() && host()?.lowercased() == other.host()?.lowercased()
      && port(self) == port(other)
  }
}

enum FormEncoding {
  private static let allowed = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

  static func encode(_ fields: [(name: String, value: String)]) -> String {
    fields.map { "\(escape($0.name))=\(escape($0.value))" }.joined(separator: "&")
  }

  private static func escape(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
  }
}

extension HTTPURLResponse {
  /// The strings in a header such as `"orders", "bag"`.
  func quotedList(_ header: String) -> Set<String> {
    let items = (value(forHTTPHeaderField: header) ?? "").split(separator: ",")
    return Set(items.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) }.filter { !$0.isEmpty })
  }
}
