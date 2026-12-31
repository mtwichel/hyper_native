import Observation

extension Element {
  /// Whether a tap on its header opens and closes a section. It needs one for that.
  var isCollapsible: Bool {
    tag == "section" && self["collapsible"] == "true" && !(self["header"] ?? "").isEmpty
  }
}

/// Which collapsible sections of a screen are open. A section that comes back with the same `id` or header is the same one.
@MainActor @Observable
final class OpenSections {
  private struct State {
    var isOpen: Bool
    var errors: String
  }

  @ObservationIgnored private var states: [String: State] = [:]
  private var toggles = 0

  func isOpen(_ section: Element) -> Bool {
    // For SwiftUI, so that a tap draws again whatever asked.
    _ = toggles
    guard section.isCollapsible else { return true }
    let errors = section.errors
    // An error that is new has to be seen. The section then stays open once it is gone.
    if !errors.isEmpty, errors != states[section.key]?.errors {
      states[section.key] = State(isOpen: true, errors: errors)
    } else {
      states[section.key]?.errors = errors
    }
    return states[section.key]?.isOpen ?? (section["expanded"] == "true")
  }

  func toggle(_ section: Element) {
    states[section.key] = State(isOpen: !isOpen(section), errors: section.errors)
    toggles += 1
  }
}

extension Element {
  fileprivate var key: String {
    if let id, !id.isEmpty { "#\(id)" } else { self["header"] ?? "" }
  }

  /// Different for every error the server sends.
  fileprivate var errors: String {
    let own = self["error"].flatMap { $0.isEmpty ? nil : "\(uid):\($0);" } ?? ""
    return own + children.map(\.errors).joined()
  }
}
