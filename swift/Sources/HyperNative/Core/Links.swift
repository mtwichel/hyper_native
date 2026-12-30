import Foundation

/// Which addresses may leave the app. `http` and `https` always, and others when the app lists them.
struct Schemes {
  /// These run code or read files, so no setting can allow them.
  private static let never: Set = ["javascript", "data", "vbscript", "blob", "file"]
  private let allowed: Set<String>

  init(_ names: Set<String> = []) {
    let letters = Set("abcdefghijklmnopqrstuvwxyz0123456789+.-")
    allowed = Set(names.map { String($0.lowercased().filter(letters.contains)) })
      .union(["http", "https"]).subtracting(Self.never)
  }

  /// The address, or nil if it may not be opened.
  func resolve(_ address: String, from base: URL) -> URL? {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: address, relativeTo: base)?.absoluteURL,
      let scheme = url.scheme?.lowercased(), allowed.contains(scheme)
    else { return nil }
    return url
  }
}
