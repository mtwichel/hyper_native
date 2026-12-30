import SwiftUI
import Testing

@testable import HyperNative

@MainActor private final class Places {
  var frames: [Int: CGRect] = [:]
}

@MainActor @Suite struct FlowLayoutTests {
  /// Where boxes of these widths, 10 high, end up in a space 100 wide.
  private func places(_ widths: [CGFloat], _ direction: LayoutDirection = .leftToRight) -> [CGPoint] {
    let places = Places()
    let row = FlowLayout {
      ForEach(widths.indices, id: \.self) { index in
        Color.red.frame(width: widths[index], height: 10)
          .background(
            GeometryReader { space -> Color in
              places.frames[index] = space.frame(in: .named("all"))
              return .clear
            })
      }
    }
    .frame(width: 100, height: 60, alignment: .topLeading)
    .coordinateSpace(.named("all"))
    .environment(\.layoutDirection, direction)
    _ = ImageRenderer(content: row).cgImage
    return widths.indices.map { places.frames[$0]?.origin ?? CGPoint(x: -1, y: -1) }
  }

  @Test func aFullRowGoesOnBelow() {
    #expect(places([40, 52, 40]) == [CGPoint(x: 0, y: 0), CGPoint(x: 48, y: 0), CGPoint(x: 0, y: 18)])
  }

  @Test func itStartsOnTheRightInRightToLeftLanguages() {
    #expect(places([40, 52, 40], .rightToLeft) == [CGPoint(x: 60, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 60, y: 18)])
  }
}
