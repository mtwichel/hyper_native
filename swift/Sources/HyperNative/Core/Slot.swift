extension Element {
  /// Tags that are part of their parent rather than something to draw.
  var isPart: Bool { ["fallback", "option", "swipe-actions", "toolbar", "search", "hidden"].contains(tag) }

  /// A section with nothing to show takes no space.
  var isEmptySection: Bool {
    tag == "section" && self["header"] == nil && self["footer"] == nil && children.drawn.isEmpty
  }
}

extension [Element] {
  /// What to draw, in order, with a key that keeps each one's identity across swaps. A slot gives way
  /// to what is in it, without changing the keys of what comes after.
  var keyed: [(key: String, element: Element)] {
    var seen: Set<String> = []
    return keyed(under: "", &seen)
  }

  var drawn: [Element] { keyed.map(\.element) }

  private func keyed(under prefix: String, _ seen: inout Set<String>) -> [(key: String, element: Element)] {
    var result: [(key: String, element: Element)] = []
    for (index, element) in enumerated() where !element.isPart {
      var key = "\(prefix)\(element.tag)/\(index)"
      if let id = element.id, seen.insert(id).inserted { key = "#\(id)" }
      if element.tag == "slot" {
        result += element.children.keyed(under: "\(key)/", &seen)
      } else {
        result.append((key, element))
      }
    }
    return result
  }
}
