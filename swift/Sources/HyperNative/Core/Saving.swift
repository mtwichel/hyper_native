import Foundation

/// Where the user is: every stack and sheet by URL, and what they entered but have not
/// sent. No content, since the server has a newer copy.
struct SavedApp: Codable {
  struct Screen: Codable {
    var url: URL
    var title: String
    /// By field key.
    var input: [String: String]
    /// Missing in what an earlier version saved, as is `SavedApp.link`.
    var isLinked: Bool?
  }

  final class Layer: Codable {
    /// Nil in an app without tabs, and for sheets.
    let tab: String?
    let isCover: Bool
    /// The first one is the root.
    let screens: [Screen]
    let presented: Layer?

    @MainActor
    init(_ layer: HyperNative.Layer, tab: String?, input: (HyperNative.Screen) -> [String: String]) {
      self.tab = tab
      isCover = layer.style == .cover
      screens = layer.screens.map { Screen(url: $0.url, title: $0.title, input: input($0), isLinked: $0.isLinked) }
      presented = layer.presented.map { Layer($0, tab: nil, input: input) }
    }
  }

  var tab: String
  var layers: [Layer]
  /// One that waits until the user has signed in.
  var link: URL?
}
