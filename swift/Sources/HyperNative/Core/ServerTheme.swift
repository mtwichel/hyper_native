import Foundation

/// The colors in a `<theme>`, by name. Whatever it leaves out stays as the app has it.
struct ServerTheme: Equatable {
  /// Both as `0xRRGGBB`.
  struct Pair: Equatable {
    var light: UInt32
    var dark: UInt32
  }

  private(set) var colors: [String: Pair] = [:]

  init() {}

  /// Leaves out a color that can't be read, so that one mistake doesn't cost the others.
  init(_ root: Element) {
    for element in root.children where element.tag == "color" {
      guard let name = element["name"], let light = Self.parse(element["value"]),
        let dark = Self.parse(element["dark"] ?? element["value"])
      else { continue }
      colors[name] = Pair(light: light, dark: dark)
    }
  }

  private static func parse(_ text: String?) -> UInt32? {
    guard let text, text.hasPrefix("#"), text.utf8.count == 7, text.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
    return UInt32(text.dropFirst(), radix: 16)
  }
}

/// The last `<theme>` from the server, which the app opens with the next time.
struct SavedTheme: Codable {
  var url: URL
  var etag: String?
  var markup: Data
}
