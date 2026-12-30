import SwiftUI

/// A row that goes on below when it is full.
struct FlowLayout: Layout {
  var spacing: Double = 8
  /// Where each one is within its line: 0 at the top, 1 at the bottom.
  var align: Double = 0.5

  private struct Line {
    var items: [(index: Int, size: CGSize)] = []
    var width: CGFloat = 0
    var height: CGFloat { items.map(\.size.height).max() ?? 0 }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let lines = lines(of: subviews, within: proposal.width)
    let gaps = spacing * Double(max(0, lines.count - 1))
    return CGSize(width: lines.map(\.width).max() ?? 0, height: lines.map(\.height).reduce(0, +) + gaps)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for line in lines(of: subviews, within: bounds.width) {
      var x = bounds.minX
      for (index, size) in line.items {
        let point = CGPoint(x: x, y: y + (line.height - size.height) * align)
        subviews[index].place(at: point, proposal: ProposedViewSize(size))
        x += size.width + spacing
      }
      y += line.height + spacing
    }
  }

  private func lines(of subviews: Subviews, within width: CGFloat?) -> [Line] {
    var lines: [Line] = []
    for (index, subview) in subviews.enumerated() {
      let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
      // Half a point, since sizes are rounded.
      if let last = lines.last, last.width + spacing + size.width <= (width ?? .infinity) + 0.5 {
        lines[lines.count - 1].width += spacing + size.width
      } else {
        lines.append(Line(width: size.width))
      }
      lines[lines.count - 1].items.append((index, size))
    }
    return lines
  }
}
