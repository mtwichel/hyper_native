#if os(iOS) || os(macOS)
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

    @Test func aQuietItemCanBeRead() {
      #expect(Theme(secondary: .mint).quiet == .mint)
      // The darkest and lightest that a row can be behind it.
      for (scheme, row) in [(ColorScheme.light, Float(0.92)), (.dark, 0.18)] {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let color = Theme().quiet.resolve(in: environment)
        func luminance(_ gray: Float) -> Float { pow((gray + 0.055) / 1.055, 2.4) }
        let text = luminance(color.red * color.opacity + row * (1 - color.opacity))
        let behind = luminance(row)
        #expect((max(text, behind) + 0.05) / (min(text, behind) + 0.05) >= 4.5)
      }
    }

    @Test func aColorFollowsDarkMode() {
    #if os(iOS)
      let color = UIColor(Color(light: .white, dark: .black))
      let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
      let dark = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
      var (white, black) = (CGFloat.zero, CGFloat.zero)
      light.getRed(&white, green: nil, blue: nil, alpha: nil)
      dark.getRed(&black, green: nil, blue: nil, alpha: nil)
    #else
      let color = NSColor(Color(light: .white, dark: .black))
      var (white, black) = (CGFloat.zero, CGFloat.zero)
      NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
        white = color.usingColorSpace(.sRGB)!.redComponent
      }
      NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
        black = color.usingColorSpace(.sRGB)!.redComponent
      }
    #endif
      #expect(white > 0.99)
      #expect(black < 0.01)
    }
  }
#endif
