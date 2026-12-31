import Foundation

/// What the app around a `HyperView` can ask of it. Make one, keep it, and give it to the view.
///
/// It works from the start: a link that arrives before the view does is opened as soon as it can be. With
/// several windows, it is about the one that was used last.
@MainActor
public final class HyperController {
  private(set) weak var app: HyperApp?
  private var link: String?

  public init() {}

  /// Opens the screen at a link or path from outside the app, such as a universal link or a notification.
  /// Someone who has to sign in first gets it after that. Links to other servers are ignored.
  public func open(_ link: String) {
    if let app { Task { await app.open(link: link) } } else { self.link = link }
  }

  public func open(_ link: URL) { open(link.absoluteString) }

  /// Call it when the push service has a new token. The app then asks the `push` function for it.
  public func pushTokenChanged() { app?.refreshPush() }

  func attach(_ app: HyperApp) {
    self.app = app
    if let link { open(link) }
    link = nil
  }
}
