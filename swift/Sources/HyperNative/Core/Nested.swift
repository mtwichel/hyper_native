extension Element {
  /// Whether something inside has taps of its own. `handlesTaps` says it of a tag, and is nil for an unknown one.
  func holdsControl(_ handlesTaps: (String) -> Bool?) -> Bool {
    children.contains { child in
      switch child.tag {
      case "fallback": handlesTaps(tag) == nil && child.holdsControl(handlesTaps)
      case _ where child.isPart: false
      default: child.isControl(handlesTaps) || child.holdsControl(handlesTaps)
      }
    }
  }

  private func isControl(_ handlesTaps: (String) -> Bool?) -> Bool {
    isTappable || isCollapsible || handlesTaps(tag) == true || (tag == "image" && self["zoom"] == "true")
      || (tag == "video" && self["controls"] != "none")
  }

  /// All that a `text` says, with the words of its links.
  private var sentence: String { children.isEmpty ? text : children.map(\.sentence).joined() }

  /// What VoiceOver calls a control that has others inside, which it reads by themselves.
  func spokenName(_ handlesTaps: (String) -> Bool?) -> String {
    if tag == "image" { return pictureLabel ?? "" }
    if let title = self["title"] ?? self["label"] ?? self["name"] {
      return [title, self["subtitle"], self["message"], self["detail"]].compactMap { $0 }.joined(separator: ", ")
    }
    if tag == "text" { return sentence }
    let inside = children.filter { !$0.isPart && !$0.isControl(handlesTaps) }
    return ([text] + inside.map { $0.spokenName(handlesTaps) }).filter { !$0.isEmpty }.joined(separator: ", ")
  }

  /// An `item` draws no children but these.
  @MainActor func warnAboutIgnoredChildren() {
    for child in children where !child.isPart && !["leading", "trailing"].contains(child.tag) {
      warn("<item> ignores <\(child.tag)>. Put it in <leading> or <trailing>, or register the whole row as a component.")
    }
  }
}
