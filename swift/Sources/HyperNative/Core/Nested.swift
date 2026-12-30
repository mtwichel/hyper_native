extension Element {
  /// Whether something inside has taps of its own. `handlesTaps` says it of a tag, and is nil for an unknown one.
  func holdsControl(_ handlesTaps: (String) -> Bool?) -> Bool {
    children.contains { child in
      switch child.tag {
      case "fallback": handlesTaps(tag) == nil && child.holdsControl(handlesTaps)
      case _ where child.isPart: false
      default: child.isTappable || handlesTaps(child.tag) == true || child.holdsControl(handlesTaps)
      }
    }
  }

  /// What VoiceOver calls a control that has others inside, which it reads by themselves.
  func spokenName(_ handlesTaps: (String) -> Bool?) -> String {
    if let title = self["title"] ?? self["label"] ?? self["name"] {
      return [title, self["subtitle"], self["detail"]].compactMap { $0 }.joined(separator: ", ")
    }
    let inside = children.filter { !$0.isPart && !$0.isTappable && handlesTaps($0.tag) != true }
    return ([text] + inside.map { $0.spokenName(handlesTaps) }).filter { !$0.isEmpty }.joined(separator: ", ")
  }

  /// An `item` draws no children but these.
  @MainActor func warnAboutIgnoredChildren() {
    for child in children where !child.isPart && !["leading", "trailing"].contains(child.tag) {
      warn("<item> ignores <\(child.tag)>. Put it in <leading> or <trailing>, or register the whole row as a component.")
    }
  }

  /// Tags that are part of their parent rather than something to draw.
  var isPart: Bool { ["fallback", "option", "swipe-actions", "toolbar", "search"].contains(tag) }
}
