/// What can be on top of an `image`: a badge in a corner, and a progress bar along the lower edge.
enum Corner: String, CaseIterable {
  case topLeading = "top-leading"
  case topTrailing = "top-trailing"
  case bottomLeading = "bottom-leading"
  case bottomTrailing = "bottom-trailing"
}

extension Element {
  func badges(in corner: Corner) -> [Element] {
    children.drawn.filter {
      $0.tag == "badge" && ($0["corner"].flatMap(Corner.init) ?? .bottomTrailing) == corner
    }
  }

  /// A circle has no lower edge.
  var progressBar: Element? {
    self["shape"] == "circle" ? nil : children.drawn.first { $0.tag == "progress" && $0.progressValue != nil }
  }

  /// From 0 to 1.
  var progressValue: Double? { self["value"].flatMap(Double.init).flatMap { $0.isFinite ? min(max($0, 0), 1) : nil } }

  /// What a screen reader says of an `image`, with all that is on it.
  var pictureLabel: String? {
    let badges = children.drawn.filter { $0.tag == "badge" }.map(\.text)
    let progress = progressBar?.progressValue.map { "\(Int(($0 * 100).rounded()))%" }
    let parts = ([self["label"]] + badges + [progress]).compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }
}
