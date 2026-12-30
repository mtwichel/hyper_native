// The views are iOS only, so these need a simulator or Mac Catalyst.
#if os(iOS)
  import SwiftUI
  import Testing
  @testable import HyperNative

  @MainActor struct ThemeTests {
    @Test func whatIsLeftOutLooksAsTheSystemHasIt() {
      let theme = Theme(success: .mint)
      #expect(theme.tone("success") == .mint)
      #expect(theme.tone("accent") == .accentColor)
      #expect(theme.tone("secondary") == .secondary)
      #expect(theme.tone("warning") == .orange)
      #expect(theme.tone("danger") == .red)
      #expect(theme.tone("shiny") == nil)
      #expect(theme.tone(nil) == nil)
    }

    @Test func aColorFollowsDarkMode() {
      let color = UIColor(Color(light: .white, dark: .black))
      let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
      let dark = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
      var (white, black) = (CGFloat.zero, CGFloat.zero)
      light.getRed(&white, green: nil, blue: nil, alpha: nil)
      dark.getRed(&black, green: nil, blue: nil, alpha: nil)
      #expect(white > 0.99)
      #expect(black < 0.01)
    }
  }
#endif
