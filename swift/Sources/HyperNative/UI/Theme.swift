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
    /// Behind the title and buttons at the top of a screen, and behind the tabs.
    public var bar: Color?
    /// The title, buttons and tabs in those bars. Without one it is black or white, whichever is easier to read on `bar`.
    public var onBar: Color?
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
    /// Sizes and weights for the styles of `text`, and for whatever else the client draws in the same style.
    public var text: [TextStyle: TextLook]
    /// The label of a filled button, on the accent. Not in bars, where the system chooses.
    public var onAccent: Color?
    /// Of buttons that are filled or have an outline.
    public var buttonShape: ButtonBorderShape?

    /// What `style` can name on a `text`. A `quote` looks like `body`.
    public enum TextStyle: Sendable { case title, headline, body, subheadline, caption }

    /// `size` is for the standard text size, and follows the user's from there.
    public struct TextLook: Sendable, Equatable {
      public var size: CGFloat?
      public var weight: Font.Weight?

      public init(size: CGFloat? = nil, weight: Font.Weight? = nil) {
        self.size = size
        self.weight = weight
      }
    }

    public init(
      accent: Color? = nil, background: Color? = nil, row: Color? = nil, secondary: Color? = nil,
      success: Color? = nil, warning: Color? = nil, danger: Color? = nil, titleFont: PlatformFont? = nil,
      bodyFont: PlatformFont? = nil, text: [TextStyle: TextLook] = [:], onAccent: Color? = nil,
      buttonShape: ButtonBorderShape? = nil, bar: Color? = nil, onBar: Color? = nil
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
      self.text = text
      self.onAccent = onAccent
      self.buttonShape = buttonShape
      self.bar = bar
      self.onBar = onBar
    }

    /// For an item that matters less. The system's own secondary color is too light to read as a title.
    var quiet: Color { secondary ?? Color(light: .black.opacity(0.62), dark: .white.opacity(0.62)) }

    /// What is on a bar, or nil if the system decides that.
    var barContent: Color? { onBar ?? bar?.readable }

    /// This theme, with the colors that the server has sent in place of its own.
    func merging(_ server: ServerTheme) -> Theme {
      func color(_ name: String) -> Color? {
        server.colors[name].map { Color(light: Color(rgb: $0.light), dark: Color(rgb: $0.dark)) }
      }
      var theme = self
      if let accent = color("accent") {
        theme.accent = accent
        // The app's own goes with its own accent.
        if onAccent != nil { theme.onAccent = accent.readable }
      }
      if let bar = color("bar") {
        theme.bar = bar
        theme.onBar = nil
      }
      theme.onBar = color("on-bar") ?? theme.onBar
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

    func look(of style: Font.TextStyle) -> TextLook {
      let name: TextStyle? =
        switch style {
        case .title2: .title
        case .headline: .headline
        case .body: .body
        case .subheadline: .subheadline
        case .caption: .caption
        default: nil
        }
      return name.flatMap { text[$0] } ?? TextLook()
    }

    /// How large a style is with the user's text size: the theme's own, or else the system's.
    func size(of style: Font.TextStyle, at size: DynamicTypeSize) -> CGFloat {
      look(of: style).size.map { PlatformFont.scaled($0, as: style, at: size) } ?? PlatformFont.systemSize(of: style, at: size)
    }

    /// The body font as large as a style is.
    func bodyFont(_ style: Font.TextStyle, at size: DynamicTypeSize) -> PlatformFont? {
      bodyFont?.withSize(self.size(of: style, at: size))
    }

    /// Nil if the theme says nothing about the font or size of a style.
    func font(_ style: Font.TextStyle, at size: DynamicTypeSize) -> Font? {
      if let font = bodyFont(style, at: size) { return Font(font as CTFont) }
      return look(of: style).size == nil ? nil : .system(size: self.size(of: style, at: size))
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
      let look = registry?.theme.look(of: style).weight
      let own = registry?.theme.font(style, at: size) ?? (look == nil ? nil : .system(style))
      let font = (own ?? fallback).map { font in
        // The system's headline has this weight already.
        (look ?? weight ?? (style == .headline ? .semibold : nil)).map(font.weight) ?? font
      }
      if let font { content.font(font) } else { content }
    }
  }

  extension Color {
    /// Whether white is easier to read on this than black.
    func isDark(in scheme: ColorScheme) -> Bool {
      var environment = EnvironmentValues()
      environment.colorScheme = scheme
      let color = resolve(in: environment)
      return 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue <= 0.179
    }

    /// The one that this is in `scheme`, wherever it is then drawn.
    func fixed(in scheme: ColorScheme) -> Color {
      var environment = EnvironmentValues()
      environment.colorScheme = scheme
      return Color(resolve(in: environment))
    }

    /// Black or white, whichever is easier to read on this.
    var readable: Color {
      Color(light: isDark(in: .light) ? .white : .black, dark: isDark(in: .dark) ? .white : .black)
    }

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

    /// Unlike `foregroundStyle`, leaves the color around it alone when there is none.
    @ViewBuilder func colored(_ color: Color?) -> some View {
      if let color { foregroundStyle(color) } else { self }
    }

    @ViewBuilder func buttonShape(_ shape: ButtonBorderShape?) -> some View {
      if let shape { buttonBorderShape(shape) } else { self }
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
  }
#endif
