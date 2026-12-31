#if os(iOS) || os(macOS)
  import SwiftUI

  #if os(iOS)
    public typealias PlatformFont = UIFont

    extension Color {
      static var page: Color { Color(uiColor: .systemBackground) }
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
