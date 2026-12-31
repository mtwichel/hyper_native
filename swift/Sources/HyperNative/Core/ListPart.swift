/// A piece of a screen that has a list or grid, all of which scrolls as one.
struct ListPart {
  enum Kind {
    /// Elements beside a list, which are not rows.
    case content
    /// Rows that belong together. Those outside a section form groups of their own.
    case rows(header: String?, footer: String?)
    /// The cards of a grid, which are not rows either.
    case cards(Grid)
  }

  let key: String
  let kind: Kind
  var elements: [(key: String, element: Element)]
}

extension Element {
  /// Whether it is a list or grid that scrolls with the screen, or a form or slot around one.
  var holdsList: Bool {
    tag == "list" || tag == "grid" || (["form", "slot"].contains(tag) && children.contains(where: \.holdsList))
  }

  static let misplacedList =
    "A <list> or <grid> scrolls with its screen, and draws only the rows in view, if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, so all of it is drawn at once."
}

extension [Element] {
  var listParts: [ListPart] {
    var parts: [ListPart] = []
    collectParts(under: "", into: &parts)
    return parts
  }

  /// The lists and forms that `listParts` takes apart, which may still have a trigger.
  var takenApart: [Element] {
    drawn.filter(\.holdsList).flatMap { [$0] + ($0.tag == "form" ? $0.children.takenApart : []) }
  }

  private func collectParts(under prefix: String, into parts: inout [ListPart]) {
    for (key, element) in keyed {
      let key = prefix + key
      if element.tag == "list" {
        element.collectRows(under: "\(key)/", into: &parts)
      } else if element.tag == "grid" {
        let cards = element.children.keyed.map { (key: "\(key)/\($0.key)", element: $0.element) }
        parts.append(ListPart(key: key, kind: .cards(Grid(element)), elements: cards))
      } else if element.holdsList {
        element.children.collectParts(under: "\(key)/", into: &parts)
      } else if let last = parts.last, case .content = last.kind {
        parts[parts.count - 1].elements.append((key, element))
      } else {
        // Counted, so that one stays when something appears before what it starts with.
        let count = parts.filter { if case .content = $0.kind { true } else { false } }.count
        parts.append(ListPart(key: "content/\(count)", kind: .content, elements: [(key, element)]))
      }
    }
  }
}

extension Element {
  fileprivate func collectRows(under prefix: String, into parts: inout [ListPart]) {
    var isLoose = false
    var looseCount = 0
    for (key, element) in children.keyed where !element.isEmptySection {
      let key = prefix + key
      if element.tag == "section" {
        let rows = element.children.keyed.map { (key: "\(key)/\($0.key)", element: $0.element) }
        parts.append(ListPart(key: key, kind: .rows(header: element["header"], footer: element["footer"]), elements: rows))
      } else if isLoose {
        parts[parts.count - 1].elements.append((key, element))
      } else {
        looseCount += 1
        parts.append(ListPart(key: "\(prefix)loose/\(looseCount)", kind: .rows(header: nil, footer: nil), elements: [(key, element)]))
      }
      isLoose = element.tag != "section"
    }
  }
}
