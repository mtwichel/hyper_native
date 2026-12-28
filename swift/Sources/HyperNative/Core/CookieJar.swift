import Foundation

/// Keeps cookies as a browser does (RFC 6265). Those with a `Max-Age` or `Expires` are also
/// written to a file, and are there again the next time the app starts.
///
/// The system's `HTTPCookieStorage` writes seconds later, and loses them if the app ends before.
public final class CookieJar: @unchecked Sendable {
  private struct Cookie: Codable {
    var name: String
    var value: String
    var domain: String
    /// Whether only `domain` itself gets it, and not what is under it.
    var isHostOnly: Bool
    var path: String
    var isSecure: Bool
    /// Nil for as long as the process lives.
    var expires: Date?

    func replaces(_ other: Cookie) -> Bool {
      name == other.name && domain == other.domain && path == other.path
    }
  }

  /// The app's own jar. Its file is private, and stays out of backups.
  public static let shared = CookieJar(
    file: .applicationSupportDirectory.appending(path: "hyper_native_cookies.json"))

  private let file: URL?
  private let now: @Sendable () -> Date
  private let lock = NSLock()
  private var cookies: [Cookie] = []

  public init(file: URL? = nil, now: @escaping @Sendable () -> Date = { .now }) {
    self.file = file
    self.now = now
    if let data = file.flatMap({ try? Data(contentsOf: $0) }) {
      cookies = (try? JSONDecoder().decode([Cookie].self, from: data)) ?? []
    }
  }

  /// The `Cookie` header for a request, or nil if there is nothing to send.
  public func header(for url: URL) -> String? {
    lock.withLock {
      removeExpired()
      guard let host = url.host()?.lowercased() else { return nil }
      let path = url.path().isEmpty ? "/" : url.path()
      let sent = cookies.enumerated().filter { _, cookie in
        (host == cookie.domain || (!cookie.isHostOnly && Self.isUnder(host, cookie.domain)))
          && (!cookie.isSecure || url.scheme == "https") && Self.covers(cookie.path, path)
      }
      if sent.isEmpty { return nil }
      // The most specific one first, and otherwise in the order they came.
      return sent.sorted { ($1.element.path.count, $0.offset) < ($0.element.path.count, $1.offset) }
        .map { "\($0.element.name)=\($0.element.value)" }.joined(separator: "; ")
    }
  }

  func store(_ response: HTTPURLResponse) {
    guard let header = response.value(forHTTPHeaderField: "Set-Cookie"), let url = response.url else { return }
    // Several arrive as one, joined by commas. Dates have commas too, but no name and "=" after them.
    store(header.split(separator: /,(?=\s*[^;,=\s]+=)/).map(String.init), from: url)
  }

  /// Takes in the `Set-Cookie` headers of a response from `url`.
  public func store(_ headers: [String], from url: URL) {
    lock.withLock {
      for cookie in headers.compactMap({ parse($0, url) }) {
        if let old = cookies.firstIndex(where: cookie.replaces) {
          cookies[old] = cookie
        } else {
          cookies.append(cookie)
        }
      }
      removeExpired()
      save()
    }
  }

  /// Forgets every cookie, for every server.
  public func clear() {
    lock.withLock {
      cookies = []
      save()
    }
  }

  private func removeExpired() {
    let now = now()
    cookies.removeAll { $0.expires.map { $0 <= now } ?? false }
  }

  /// If this fails, they still count until the process ends.
  private func save() {
    guard var file, let data = try? JSONEncoder().encode(cookies.filter { $0.expires != nil }) else { return }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? file.setResourceValues(values)
  }

  private func parse(_ header: String, _ url: URL) -> Cookie? {
    func pair(_ text: Substring) -> (String, String) {
      let parts = text.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      func trimmed(_ part: Substring) -> String { part.trimmingCharacters(in: .whitespaces) }
      return (trimmed(parts[0]), parts.count > 1 ? trimmed(parts[1]) : "")
    }
    let parts = header.split(separator: ";", omittingEmptySubsequences: false)
    guard let host = url.host()?.lowercased(), let first = parts.first, first.contains("=") else { return nil }
    let (name, value) = pair(first)
    if name.isEmpty { return nil }
    let attributes = Dictionary(
      parts.dropFirst().map(pair).map { ($0.lowercased(), $1) }, uniquingKeysWith: { _, last in last })

    var domain = attributes["domain"]?.lowercased() ?? ""
    if domain.hasPrefix(".") { domain.removeFirst() }
    // A server can't set a cookie for another one.
    if !domain.isEmpty, domain != host, !Self.isUnder(host, domain) { return nil }
    let isSecure = attributes["secure"] != nil
    if isSecure, url.scheme != "https" { return nil }

    var expires = attributes["expires"].flatMap(Self.date)
    if let maxAge = attributes["max-age"].flatMap(Int.init) {
      // At most 400 days, as in browsers.
      expires = maxAge <= 0 ? .distantPast : now().addingTimeInterval(Double(min(maxAge, 34_560_000)))
    }
    var path = attributes["path"] ?? ""
    if !path.hasPrefix("/") {
      path = url.path().lastIndex(of: "/").map { String(url.path()[..<$0]) } ?? ""
      if path.isEmpty { path = "/" }
    }
    return Cookie(
      name: name, value: value, domain: domain.isEmpty ? host : domain, isHostOnly: domain.isEmpty, path: path,
      isSecure: isSecure, expires: expires)
  }

  private static func isUnder(_ host: String, _ domain: String) -> Bool {
    host.hasSuffix(".\(domain)") && host.contains(where: \.isLetter) && !host.contains(":")
  }

  private static func covers(_ cookie: String, _ path: String) -> Bool {
    path == cookie || path.hasPrefix(cookie.hasSuffix("/") ? cookie : cookie + "/")
  }

  /// Such as `Wed, 21 Oct 2026 07:28:00 GMT`.
  private static func date(_ text: String) -> Date? {
    let pattern = /(\d{1,2})[ -]([A-Za-z]{3})[a-z]*[ -](\d{2,4}) (\d{1,2}):(\d{2}):(\d{2})/
    let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    guard let match = text.firstMatch(of: pattern)?.output, let month = months.firstIndex(of: match.2.lowercased()),
      let year = Int(match.3)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar.date(
      from: DateComponents(
        year: year >= 100 ? year : year < 70 ? 2000 + year : 1900 + year, month: month + 1, day: Int(match.1),
        hour: Int(match.4), minute: Int(match.5), second: Int(match.6)))
  }
}
