#if os(iOS) || os(macOS)
  import SwiftUI
  import Testing
  @testable import HyperNative

  /// Not on the main actor, as in an app that keeps its theme as a constant. It is enough that this compiles.
  private enum Brand {
    static let theme = Theme(accent: .brown, titleFont: PlatformFont(name: "Georgia-Bold", size: 17))
  }

  @MainActor struct ThemeTests {
    @Test func aThemeCanBeAPlainConstant() async {
      let accent = await Task.detached { Brand.theme.accent }.value
      #expect(accent == .brown)
    }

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

    @Test func theBodyFontHasTheSizesOfTheSystem() throws {
      let theme = Theme(bodyFont: PlatformFont(name: "Georgia", size: 99))
      func size(_ style: Font.TextStyle, at size: DynamicTypeSize = .large) throws -> CGFloat {
        let font = try #require(theme.bodyFont(style, at: size))
        #expect(font.familyName == "Georgia")
        return font.pointSize
      }
      #expect(try size(.body) == PlatformFont.preferredFont(forTextStyle: .body).pointSize)
      #expect(try size(.caption) < size(.body))
      #expect(try size(.body) < size(.title2))
      // Text doesn't scale on a Mac.
      #if os(iOS) && !targetEnvironment(macCatalyst)
        #expect(try size(.body, at: .accessibility3) > size(.body, at: .xxxLarge))
        #expect(try size(.caption, at: .small) < size(.caption, at: .xxLarge))
      #endif
      #expect(Theme().bodyFont(.body, at: .large) == nil)
    }

    @Test func aStyleHasASizeAndWeightOfItsOwn() throws {
      let theme = Theme(bodyFont: PlatformFont(name: "Georgia", size: 99), text: [.title: .init(size: 40, weight: .heavy)])
      #expect(theme.bodyFont(.title2, at: .large)?.pointSize == 40)
      #expect(theme.look(of: .title2).weight == .heavy)
      #expect(theme.size(of: .body, at: .large) == Theme().size(of: .body, at: .large))
      // Not one that the server can name.
      #expect(theme.look(of: .footnote) == .init())
      // Text doesn't scale on a Mac.
      #if os(iOS) && !targetEnvironment(macCatalyst)
        #expect(theme.size(of: .title2, at: .accessibility3) > 40)
        #expect(theme.size(of: .title2, at: .small) < 40)
      #endif
    }

    @Test func aStyleWithoutOneKeepsTheFontOfTheSystem() {
      #expect(Theme().font(.body, at: .large) == nil)
      #expect(Theme(text: [.title: .init(size: 40)]).font(.body, at: .large) == nil)
      #expect(Theme(text: [.title: .init(weight: .heavy)]).font(.title2, at: .large) == nil)
      #expect(Theme(text: [.title: .init(size: 40)]).font(.title2, at: .large) == .system(size: 40))
    }

    @Test func textOnAColorCanBeRead() {
      let colors = [Color.black, .white, Color(red: 0.48, green: 0.31, blue: 0.18)]
      #expect(colors.map { $0.isDark(in: .light) } == [true, false, true])
    }

    @Test func whatIsOnABarCanBeRead() throws {
      func white(_ theme: Theme, _ scheme: ColorScheme) throws -> Float {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return try #require(theme.barContent).resolve(in: environment).red
      }
      let theme = Theme(bar: Color(light: .white, dark: .black))
      #expect(try white(theme, .light) < 0.01)
      #expect(try white(theme, .dark) > 0.99)
      #expect(Theme(bar: .white, onBar: .mint).barContent == .mint)
      #expect(Theme().barContent == nil)
    }

    @Test func aFixedColorStaysInDarkMode() {
      let color = Color(light: .white, dark: .black).fixed(in: .light)
      #expect(!color.isDark(in: .light) && !color.isDark(in: .dark))
      #expect(Color(light: .white, dark: .black).fixed(in: .dark).isDark(in: .light))
    }

    // A test on a Mac has no app, which a navigation bar needs there.
    #if os(iOS) && !targetEnvironment(macCatalyst)
      /// The clock above a bar has the color that suits it.
      @Test(arguments: [(Color.black, UIUserInterfaceStyle.dark), (.white, .light)])
      func aBarHasTheLookOfItsColor(_ bar: Color, _ style: UIUserInterfaceStyle) async throws {
        func find(_ view: UIView) -> UINavigationBar? { view as? UINavigationBar ?? view.subviews.lazy.compactMap(find).first }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        window.rootViewController = UIHostingController(
          rootView: NavigationStack { Text("Coffee").navigationTitle("Menu").bars(Theme(bar: bar), page: nil) }
        )
        window.isHidden = false
        window.layoutIfNeeded()
        for _ in 0..<100 where find(window)?.overrideUserInterfaceStyle != style { try await pause(20) }
        #expect(try #require(find(window)).overrideUserInterfaceStyle == style)
      }
    #endif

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
