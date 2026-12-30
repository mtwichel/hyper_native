import Foundation

/// A page for signing in that is open now, outside the app.
struct SignIn {
  /// How it ended: with the address that the browser was sent back to, or without one.
  enum Result {
    case returned(URL), cancelled, failed
  }

  /// What to ask the app's own server for afterwards.
  let callback: URL
  /// From the address of the page. Whoever comes back has to know it.
  let state: String

  /// Nil if the page or the callback is not one that may be used.
  init?(page: URL?, callback: URL?) {
    guard let page, let callback, ["http", "https"].contains(page.scheme?.lowercased()),
      let state = Self.states(in: page).first, !state.isEmpty
    else { return nil }
    self.callback = callback
    self.state = state
  }

  /// What to ask the server for. Nil if it was not this sign-in that ended.
  func answer(to result: Result) -> URL? {
    guard case .returned(let url) = result else { return callback.adding(query: "cancelled=true") }
    guard Self.states(in: url) == [state], let query = url.query(percentEncoded: true) else { return nil }
    return callback.adding(query: query)
  }

  private static func states(in url: URL) -> [String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems ?? []
    return items.filter { $0.name == "state" }.map { $0.value ?? "" }
  }
}

extension Element {
  /// Whether it opens a page for signing in.
  var isSignIn: Bool { attributes["open"] == "auth" }
}
