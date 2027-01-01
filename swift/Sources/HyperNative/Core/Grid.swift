/// How a `<grid>` shares its width.
struct Grid {
  let spacing: Double
  private let leastWidth: Double

  init(_ element: Element) {
    spacing = max(0, element["spacing"].flatMap { Double($0) } ?? 12)
    leastWidth = max(1, element["min-item-width"].flatMap { Double($0) } ?? 160)
  }

  /// As many as fit. Larger text needs wider cards, and so fewer of them.
  func columns(in width: Double, textScale: Double) -> Int {
    Int(min(100, max(1, (width + spacing) / (leastWidth * textScale + spacing))))
  }
}
