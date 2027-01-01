#if os(iOS) || os(macOS)
  import SwiftUI

  #if os(iOS)
    public typealias PlatformFont = UIFont

    extension Color {
      static var page: Color { Color(uiColor: .systemBackground) }
      /// Behind a list.
      static var groupedPage: Color { Color(uiColor: .systemGroupedBackground) }
      static var card: Color { Color(uiColor: .secondarySystemBackground) }
      /// Behind rows that are not in a list of the system's.
      static var groupedRow: Color { Color(uiColor: .secondarySystemGroupedBackground) }
      static var quietFill: Color { Color(uiColor: .secondarySystemFill) }
    }
  #else
    public typealias PlatformFont = NSFont

    extension Color {
      static var page: Color { Color(nsColor: .windowBackgroundColor) }
      static var card: Color { Color(nsColor: .quaternarySystemFill) }
      static var groupedRow: Color { Color(nsColor: .quaternarySystemFill) }
      static var quietFill: Color { Color(nsColor: .secondarySystemFill) }
    }
  #endif

  extension PlatformFont {
    private static func platform(_ style: Font.TextStyle) -> PlatformFont.TextStyle {
      switch style {
      case .title2: .title2
      case .headline: .headline
      case .subheadline: .subheadline
      case .footnote: .footnote
      case .caption: .caption1
      default: .body
      }
    }

    /// A size of the app's own, which grows as the system's does. On the Mac the user's setting does not count.
    static func scaled(_ points: CGFloat, as style: Font.TextStyle, at size: DynamicTypeSize) -> CGFloat {
      #if os(iOS)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return UIFontMetrics(forTextStyle: platform(style)).scaledValue(for: points, compatibleWith: traits)
      #else
        return points
      #endif
    }

    /// How large the system's font is. On the Mac the user's setting does not count.
    static func systemSize(of style: Font.TextStyle, at size: DynamicTypeSize) -> CGFloat {
      let style = platform(style)
      #if os(iOS)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
      #else
        return preferredFont(forTextStyle: style).pointSize
      #endif
    }
  }

  extension View {
    /// The Mac has only one kind of title.
    func inlineTitle() -> some View {
      #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
      #else
        self
      #endif
    }

    /// A sheet on the Mac is as small as its content, and a list has no size of its own.
    func sheetSize(width: CGFloat = 480, height: CGFloat = 420) -> some View {
      #if os(iOS)
        self
      #else
        frame(minWidth: width, minHeight: height)
      #endif
    }
  }
#endif
