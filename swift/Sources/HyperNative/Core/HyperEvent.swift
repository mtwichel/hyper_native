import Foundation

/// Something that happened in the client, for the app's own analytics or crash reports.
public struct HyperEvent: Equatable, Sendable {
  public enum Kind: String, Sendable {
    /// A screen shows, also from a copy or by going back.
    case screen
    /// The user has used a control.
    case control
    /// A request got an error, nothing at all, or something that the client can't use.
    case failure
  }

  public let kind: Kind
  /// Of the screen or the request, without its query, which can hold what the user has entered.
  public let url: URL
  /// Of the request that a control sends, or that failed.
  public let method: String?
  /// Of the answer that a screen shows, unless that is a copy, or of the one that failed.
  public let status: Int?
  /// The control's own `id`.
  public let id: String?
}

extension URL {
  /// An address without anything that the user may have entered.
  var withoutQuery: URL {
    var parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
    parts?.query = nil
    parts?.fragment = nil
    // Nothing rather than too much.
    return parts?.url ?? URL(filePath: "/")
  }
}

extension Trigger {
  var isAutomatic: Bool {
    switch self {
    case .appear, .every, .after: true
    case .tap, .change: false
    }
  }
}
