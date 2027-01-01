import Foundation
import Testing

@testable import HyperNative

/// What is on top of an image. OverlaysTest.kt, overlays_test.dart and overlays.test.ts have the same.
struct OverlayTests {
  private func image(_ xml: String, _ attributes: String = "") throws -> Element {
    try Element.parse(Data("<image src='/a.png' \(attributes)>\(xml)</image>".utf8))
  }

  @Test func aBadgeIsInTheCornerItNames() throws {
    let element = try image(
      "<badge>a</badge><badge corner='top-leading'>b</badge><slot id='s'><badge corner='top-leading'>c</badge></slot><badge corner='middle'>d</badge>")
    #expect(Corner.allCases.map { element.badges(in: $0).map(\.text) } == [["b", "c"], [], [], ["a", "d"]])
  }

  @Test func aProgressBarNeedsAValueAndALowerEdge() throws {
    #expect(try image("<progress/><progress value='1.5'/>").progressBar?.progressValue == 1)
    #expect(try image("<progress/>").progressBar == nil)
    #expect(try image("<progress value='0.5'/>", "shape='circle'").progressBar == nil)
  }

  @Test func allOfItIsReadAsOneThing() throws {
    let overlays = "<badge>12:34</badge><progress value='0.404'/>"
    #expect(try image(overlays, "label='Lisbon'").pictureLabel == "Lisbon, 12:34, 40%")
    #expect(try image(overlays).pictureLabel == "12:34, 40%")
    #expect(try image("", "label='Lisbon'").pictureLabel == "Lisbon")
    #expect(try image("").pictureLabel == nil)
    let card = try Element.parse(Data("<card><image label='A'><badge>B</badge></image><text>C</text></card>".utf8))
    #expect(card.spokenName { _ in false } == "A, B, C")
  }
}

#if os(iOS) || os(macOS)
  import SwiftUI

  @MainActor struct OverlayViewTests {
    @Test func textOnAToneCanBeRead() {
      for scheme in [ColorScheme.light, .dark] {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let colors: [Color] = [.black, .white, .green, .orange, .red, .blue, .accentColor, Color(white: 0.46), Color(white: 0.47)]
        for color in colors {
          func luminance(_ color: Color) -> Float {
            let color = color.resolve(in: environment)
            return 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
          }
          let (text, behind) = (luminance(color.contrast(in: environment)), luminance(color))
          #expect((max(text, behind) + 0.05) / (min(text, behind) + 0.05) >= 4.5, "\(color)")
        }
      }
    }
  }
#endif
