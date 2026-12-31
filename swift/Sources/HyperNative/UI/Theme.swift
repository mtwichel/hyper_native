#if os(iOS) || os(macOS)
  import SwiftUI

  /// What an app can make its own, in one place. Whatever is left out looks as the system has it.
  /// It can be a plain `static let`. Fonts never change, although AppKit doesn't say so.
  public struct Theme: Sendable {
    /// Buttons, icons, links and `tone="accent"`. Without one, the app's own accent color.
    public var accent: Color?
    /// Behind every screen.
    public var background: Color?
    /// Behind the rows of a list.
    public var row: Color?
    /// The other tones that the server can name.
    public var secondary: Color?
    public var success: Color?
    public var warning: Color?
    public var danger: Color?
    /// For the titles of screens. They keep the sizes of iOS, whatever size it has.
    /// The Mac draws titles in its own font, so there it does nothing.
    nonisolated(unsafe) public var titleFont: PlatformFont?
    /// For all other text, except in bars and what the system draws itself: the value of a menu picker, and on
    /// the Mac filled buttons. Each text keeps the size it has in the system's font, whatever size this one
    /// has, and follows the user's text size.
    nonisolated(unsafe) public var bodyFont: PlatformFont?

    public init(
      accent: Color? = nil, background: Color? = nil, row: Color? = nil, secondary: Color? = nil,
      success: Color? = nil, warning: Color? = nil, danger: Color? = nil, titleFont: PlatformFont? = nil,
      bodyFont: PlatformFont? = nil
    ) {
      self.accent = accent
      self.background = background
      self.row = row
      self.secondary = secondary
      self.success = success
      self.warning = warning
      self.danger = danger
      self.titleFont = titleFont
      self.bodyFont = bodyFont
    }

    /// For an item that matters less. The system's own secondary color is too light to read as a title.
    var quiet: Color { secondary ?? Color(light: .black.opacity(0.62), dark: .white.opacity(0.62)) }

    /// This theme, with the colors that the server has sent in place of its own.
    func merging(_ server: ServerTheme) -> Theme {
      func color(_ name: String) -> Color? {
        server.colors[name].map { Color(light: Color(rgb: $0.light), dark: Color(rgb: $0.dark)) }
      }
      var theme = self
      theme.accent = color("accent") ?? accent
      theme.background = color("background") ?? background
      theme.row = color("row") ?? row
      theme.secondary = color("secondary") ?? secondary
      theme.success = color("success") ?? success
      theme.warning = color("warning") ?? warning
      theme.danger = color("danger") ?? danger
      return theme
    }

    func tone(_ name: String?) -> Color? {
      switch name {
      case "accent": accent ?? .accentColor
      case "secondary": secondary ?? .secondary
      case "success": success ?? .green
      case "warning": warning ?? .orange
      case "danger": danger ?? .red
      default: nil
      }
    }

    /// The body font as large as the system's own for a style.
    func bodyFont(_ style: Font.TextStyle, at size: DynamicTypeSize) -> PlatformFont? {
      bodyFont?.withSize(PlatformFont.systemSize(of: style, at: size))
    }
  }

  /// Sets a font of the theme, or else leaves the one around it alone, unless `fallback` is set.
  private struct TextFont: ViewModifier {
    let style: Font.TextStyle
    let weight: Font.Weight?
    let fallback: Font?
    @Environment(\.registry) private var registry
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
      let own = registry?.theme.bodyFont(style, at: size).map { Font($0 as CTFont) }
      let font = (own ?? fallback).map { font in
        // The system's headline has this weight already.
        (weight ?? (style == .headline ? .semibold : nil)).map(font.weight) ?? font
      }
      if let font { content.font(font) } else { content }
    }
  }

  extension Color {
    fileprivate init(rgb: UInt32) {
      func part(_ shift: UInt32) -> Double { Double(rgb >> shift & 0xFF) / 255 }
      self.init(.sRGB, red: part(16), green: part(8), blue: part(0))
    }

    /// A color that follows dark mode.
    public init(light: Color, dark: Color) {
      #if os(iOS)
        self.init(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? dark : light) })
      #else
        self.init(
          nsColor: NSColor(name: nil) {
            NSColor($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
          })
      #endif
    }
  }

  extension View {
    /// Unlike `tint`, leaves the tint around it alone when there is no color.
    @ViewBuilder func tinted(_ color: Color?) -> some View {
      if let color { tint(color) } else { self }
    }

    /// The theme's font, or the system's.
    func textFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
      modifier(TextFont(style: style, weight: weight, fallback: .system(style)))
    }

    /// The theme's font, if it has one, where the system has a look of its own.
    func bodyFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
      modifier(TextFont(style: style, weight: weight, fallback: nil))
    }

    func pageBackground(_ color: Color?) -> some View {
      scrollContentBackground(color == nil ? .automatic : .hidden)
        .background { color?.ignoresSafeArea() }
    }

    @ViewBuilder func titleFont(_ font: PlatformFont?) -> some View {
      #if os(iOS)
        if let font { background { TitleFont(font: font).accessibilityHidden(true) } } else { self }
      #else
        self
      #endif
    }
  }

#if os(iOS)
  /// SwiftUI can't set the font of a large title. This sets it on the navigation bar that the screen
  /// is in, and not on `UINavigationBar.appearance()`, which would change the rest of the app.
  private struct TitleFont: UIViewControllerRepresentable {
    let font: UIFont

    func makeUIViewController(context: Context) -> Finder { Finder() }

    // Runs again when the user changes the text size, since that is part of the environment.
    func updateUIViewController(_ finder: Finder, context: Context) {
      _ = context.environment.dynamicTypeSize
      finder.font = font
      finder.apply()
    }

    final class Finder: UIViewController {
      var font: PlatformFont?

      override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        apply()
      }

      override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        apply()
      }

      func apply() {
        guard let font, let bar = navigationController?.navigationBar else { return }
        bar.titleTextAttributes = attributes(font, as: .headline)
        bar.largeTitleTextAttributes = attributes(font, as: .largeTitle)
      }

      private func attributes(_ font: UIFont, as style: UIFont.TextStyle) -> [NSAttributedString.Key: Any] {
        // The size before the user's setting, which the metrics then apply.
        let size = UIFont.preferredFont(
          forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
        ).pointSize
        // iOS stops enlarging the small title, which has a bar of fixed height.
        let largest = style == .headline ? size * 1.25 : .greatestFiniteMagnitude
        return [
          .font: UIFontMetrics(forTextStyle: style).scaledFont(for: font.withSize(size), maximumPointSize: largest)
        ]
      }
    }
  }
#endif
#endif
