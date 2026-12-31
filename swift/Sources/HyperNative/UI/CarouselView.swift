#if os(iOS) || os(macOS)
  import SwiftUI

  /// Cards in a row that scrolls sideways, of which only those in view are drawn.
  struct CarouselView: View {
    let node: Node
    /// The row is as high as the highest card so far. By itself it would go by the first one.
    @State private var heights: [String: CGFloat] = [:]
    @State private var position = ScrollPosition()
    @State private var visible = CGRect.zero
    @Environment(\.layoutDirection) private var direction

    var body: some View {
      let cards = node.element.children.keyed
      let tallest = cards.compactMap { heights[$0.key] }.max()
      ScrollView(.horizontal) {
        LazyHStack(alignment: .top, spacing: node.double("spacing") ?? 12) {
          ForEach(cards, id: \.key) { card in
            CardWidth(width: node.double("item-width")) {
              VStack(alignment: .leading, spacing: 8) { ElementView(element: card.element, screen: node.screen) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[card.key] = $0 }
          }
        }
        .frame(minHeight: tallest, alignment: .top)
        .padding(.horizontal, node.isRow ? 0 : node.double("padding") ?? 0)
      }
      .environment(\.isRow, false)
      .environment(\.isWholeRow, false)
      .environment(\.textAlignment, .leading)
      #if os(iOS)
        .scrollIndicators(.hidden)
      #endif
      .scrollPosition($position)
      .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { visible = $1 }
      // It can have the focus itself, so that the arrow keys reach cards without a control.
      .focusable(interactions: .activate)
      .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
        let isForward = (press.key == .rightArrow) == (direction == .leftToRight)
        withAnimation { position.scrollTo(x: max(0, visible.minX + visible.width * (isForward ? 0.8 : -0.8))) }
        return .handled
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(node.string("label") ?? "")
    }
  }

  /// As wide as it should be, or else as it needs to be, up to 280.
  private struct CardWidth: Layout {
    let width: Double?

    private func proposal(_ proposed: ProposedViewSize) -> ProposedViewSize {
      ProposedViewSize(width: width ?? min(proposed.width ?? .infinity, 280), height: nil)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let size = subviews.first?.sizeThatFits(self.proposal(proposal)) ?? .zero
      return CGSize(width: width ?? min(size.width, 280), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
  }
#endif
