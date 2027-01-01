/// A piece of a screen, all of which scrolls as one.
struct ListPart {
  enum Kind {
    /// An element beside a list, which is not a row. Each is a part by itself, whether there is a list or
    /// not, so that a swap which adds or removes one leaves the others alone.
    case content
    /// Rows that belong together. Those outside a `section` form groups of their own.
    case rows(section: Element?)
    /// The cards of a grid, which are not rows either.
    case cards(Grid)
  }

  let key: String
  let kind: Kind
  var elements: [(key: String, element: Element)]
}

extension Element {
  /// Whether it is a list or grid that scrolls with the screen, or a form or slot around one. An app with a
  /// `grid` of its own (`hasOwnGrid`) draws that as any other component.
  func holdsList(hasOwnGrid: Bool = false) -> Bool {
    tag == "list" || (tag == "grid" && !hasOwnGrid)
      || (["form", "slot"].contains(tag) && children.contains { $0.holdsList(hasOwnGrid: hasOwnGrid) })
  }

  static let misplacedList =
    "A <list> or <grid> scrolls with its screen, and draws only the rows in view, if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, so all of it is drawn at once."
}

extension [Element] {
  /// Whether the rows go from edge to edge. A screen draws all its lists alike, so every one has to say so.
  var isPlain: Bool {
    let lists = takenApart().filter { $0.tag == "list" }
    return !lists.isEmpty && lists.allSatisfy { $0["style"] == "plain" }
  }

  func listParts(hasOwnGrid: Bool = false) -> [ListPart] {
    var parts: [ListPart] = []
    collectParts(under: "", hasOwnGrid: hasOwnGrid, into: &parts)
    return parts
  }

  /// The lists, grids and forms that `listParts` takes apart, which may still have a trigger.
  func takenApart(hasOwnGrid: Bool = false) -> [Element] {
    drawn.filter { ["list", "form"].contains($0.tag) || ($0.tag == "grid" && !hasOwnGrid) }
      .flatMap { [$0] + ($0.tag == "form" ? $0.children.takenApart(hasOwnGrid: hasOwnGrid) : []) }
  }

  private func collectParts(under prefix: String, hasOwnGrid: Bool, into parts: inout [ListPart]) {
    for (key, element) in keyed {
      let key = prefix + key
      if element.tag == "list" {
        element.collectRows(under: "\(key)/", into: &parts)
      } else if element.tag == "grid", !hasOwnGrid {
        let cards = element.children.keyed.map { (key: "\(key)/\($0.key)", element: $0.element) }
        parts.append(ListPart(key: key, kind: .cards(Grid(element)), elements: cards))
      } else if element.tag == "form" {
        element.children.collectParts(under: "\(key)/", hasOwnGrid: hasOwnGrid, into: &parts)
      } else {
        parts.append(ListPart(key: key, kind: .content, elements: [(key, element)]))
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
        parts.append(ListPart(key: key, kind: .rows(section: element), elements: rows))
      } else if isLoose {
        parts[parts.count - 1].elements.append((key, element))
      } else {
        looseCount += 1
        parts.append(ListPart(key: "\(prefix)loose/\(looseCount)", kind: .rows(section: nil), elements: [(key, element)]))
      }
      isLoose = element.tag != "section"
    }
  }
}

extension [ListPart] {
  /// What asks the server again and again, except in a list. A list draws only what is in view, and that is no
  /// reason for the rest to stop.
  var polling: [HyperNative.Element] {
    filter { if case .content = $0.kind { true } else { false } }.flatMap { $0.elements.map(\.element).polling }
  }
}

extension [Element] {
  fileprivate var polling: [Element] {
    drawn.flatMap { element in
      if case .every = element.trigger { [element] + element.children.polling } else { element.children.polling }
    }
  }
}
