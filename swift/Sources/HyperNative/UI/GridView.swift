#if os(iOS) || os(macOS)
  import SwiftUI

  /// The lines of a grid, each of which is a row of a List that only makes those in view.
  struct GridLines: View {
    let grid: Grid
    let cards: [(key: String, element: Element)]
    let screen: Screen
    /// What a screen without margins doesn't give it.
    var margin: CGFloat = 0
    @State private var width: CGFloat?
    @ScaledMetric private var textScale = 1.0

    private struct Line: Identifiable {
      let cards: ArraySlice<(key: String, element: Element)>
      let isLast: Bool
      var id: String { cards.first?.key ?? "" }
    }

    var body: some View {
      // Until a row has said how wide it is, there is one column, which nobody sees.
      let columns = width.map { grid.columns(in: $0, textScale: textScale) } ?? 1
      let lines = stride(from: 0, to: cards.count, by: columns).map {
        Line(cards: cards[$0..<min($0 + columns, cards.count)], isLast: $0 + columns >= cards.count)
      }
      ForEach(lines) { line in
        EvenColumns(count: columns, spacing: grid.spacing) {
          ForEach(line.cards, id: \.key) { card in
            VStack(alignment: .leading, spacing: 8) { ElementView(element: card.element, screen: screen) }
          }
        }
        .opacity(width == nil ? 0 : 1)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0 { width = $0 } }
        .padding(.horizontal, margin)
        .bodyFont(.body)
        .environment(\.isRow, false)
        .environment(\.textAlignment, .leading)
        .padding(.bottom, line.isLast ? 0 : grid.spacing)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
      }
    }
  }

  /// A grid where List has no room of its own, such as in a column.
  struct MisplacedGrid: View {
    let node: Node

    var body: some View {
      let _ = warn(Element.misplacedList)
      VStack(alignment: .leading, spacing: 0) {
        GridLines(grid: Grid(node.element), cards: node.element.children.keyed, screen: node.screen)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Columns that are all as wide, also in a line that is not full.
  private struct EvenColumns: Layout {
    let count: Int
    let spacing: Double

    private func proposal(_ width: CGFloat) -> ProposedViewSize {
      ProposedViewSize(width: max(0, (width - spacing * Double(count - 1)) / Double(count)), height: nil)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
      guard width.isFinite else { return CGSize(width: width, height: 0) }
      let heights = subviews.map { $0.sizeThatFits(self.proposal(width)).height }
      return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      let column = self.proposal(bounds.width)
      for (index, card) in subviews.enumerated() {
        let x = bounds.minX + Double(index) * ((column.width ?? 0) + spacing)
        card.place(at: CGPoint(x: x, y: bounds.minY), proposal: column)
      }
    }
  }
#endif
