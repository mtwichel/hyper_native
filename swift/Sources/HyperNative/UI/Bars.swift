#if os(iOS) || os(macOS)
  import SwiftUI

  enum BarLook {
    case normal
    /// On a picture.
    case clear
    case hidden
  }

  extension View {
    /// Colors the bars around a screen, and sets the font of its title. `page` is behind the screen itself.
    func bars(_ theme: Theme, page: Color?, look: BarLook = .normal) -> some View {
      modifier(Bars(theme: theme, page: page, look: look))
    }
  }

  private struct Bars: ViewModifier {
    let theme: Theme
    let page: Color?
    let look: BarLook
    @Environment(\.colorScheme) private var scheme

    /// With its colors as they are on the screen, since a bar has the look that suits its own color.
    private var fixed: Theme {
      var theme = theme
      theme.bar = theme.bar?.fixed(in: scheme)
      theme.onBar = theme.onBar?.fixed(in: scheme)
      return theme
    }

    func body(content: Content) -> some View {
      let theme = fixed
      let bar: ColorScheme? = theme.bar.map { $0.isDark(in: scheme) ? .dark : .light }
      #if os(iOS)
        content
          .modifier(Paint(color: theme.bar, page: page, hasBar: look == .normal))
          .background { UIKitBars(theme: theme, scheme: bar, look: look).accessibilityHidden(true) }
          .toolbarColorScheme(bar, for: .tabBar)
      #else
        content.pageBackground(page).toolbarColorScheme(bar, for: .windowToolbar).modifier(Paint(color: theme.bar))
      #endif
    }
  }

#if os(macOS)
  private struct Paint: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
      if let color {
        content.toolbarBackground(color, for: .windowToolbar).toolbarBackgroundVisibility(.visible, for: .windowToolbar)
      } else {
        content
      }
    }
  }
#else
  /// Draws the color of the navigation bar behind the screen, for as long as that is not scrolled. A bar that has
  /// a color of its own by then doesn't show a large title that arrives after it.
  private struct Paint: ViewModifier {
    let color: Color?
    let page: Color?
    let hasBar: Bool
    @State private var pulled: CGFloat = 0

    func body(content: Content) -> some View {
      if let color {
        content
          .scrollContentBackground(.hidden)
          .onScrollGeometryChange(for: CGFloat.self) { max(0, -$0.contentOffset.y - $0.contentInsets.top) } action: { pulled = $1 }
          .background(alignment: .top) {
            if hasBar { Color.clear.frame(height: pulled).background(color, ignoresSafeAreaEdges: [.top, .horizontal]) }
          }
          .background { page?.ignoresSafeArea() }
          .toolbarBackground(color, for: .tabBar)
          .toolbarBackgroundVisibility(.visible, for: .tabBar)
      } else {
        content.pageBackground(page)
      }
    }
  }

  /// SwiftUI can't set the font of a large title, and loses one that UIKit has set when it colors the bar itself.
  /// So this does both, for the screen that it is in, and not with `UINavigationBar.appearance()`, which would
  /// change the rest of the app.
  private struct UIKitBars: UIViewControllerRepresentable {
    let theme: Theme
    /// What suits the color of the bar.
    let scheme: ColorScheme?
    let look: BarLook

    func makeUIViewController(context: Context) -> Finder { Finder() }

    // Runs again when the user changes the text size, since that is part of the environment.
    func updateUIViewController(_ finder: Finder, context: Context) {
      _ = context.environment.dynamicTypeSize
      finder.theme = theme
      finder.scheme = scheme
      finder.look = look
      finder.apply()
    }

    final class Finder: UIViewController {
      var theme = Theme()
      var scheme: ColorScheme?
      var look = BarLook.normal
      private var painted: Color?
      private var wasStyled = false

      override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        apply()
      }

      override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        apply()
      }

      func apply() {
        // Leaves alone what the app may have set itself.
        let isStyled = theme.titleFont != nil || theme.barContent != nil
        guard isStyled || wasStyled, let navigation = navigationController else { return }
        wasStyled = isStyled
        let small = attributes(as: .headline)
        let large = attributes(as: .largeTitle)
        navigation.navigationBar.titleTextAttributes = small
        navigation.navigationBar.largeTitleTextAttributes = large
        guard theme.bar != nil || painted != nil else { return }
        // Makes the status bar one that can be read. SwiftUI does so only for a bar that it colors itself.
        navigation.navigationBar.overrideUserInterfaceStyle = look != .normal || scheme == nil ? .unspecified : scheme == .dark ? .dark : .light

        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithOpaqueBackground()
        scrolled.backgroundColor = theme.bar.map { UIColor($0) }
        scrolled.shadowColor = .clear
        for look in [edge, scrolled] {
          look.titleTextAttributes = small
          look.largeTitleTextAttributes = large
        }
        var screen: UIViewController = self
        while let parent = screen.parent, parent !== navigation { screen = parent }
        screen.navigationItem.scrollEdgeAppearance = theme.bar == nil ? nil : edge
        screen.navigationItem.standardAppearance = theme.bar == nil ? nil : look == .clear ? edge : scrolled
        // SwiftUI leaves the bar of floating tabs as it is.
        if traitCollection.horizontalSizeClass == .compact {
          tabBarController?.tabBar.backgroundColor = theme.bar.map { UIColor($0) }
        }
        if painted != theme.bar {
          painted = theme.bar
          // A large title that arrives together with a new color stays small otherwise.
          DispatchQueue.main.async { navigation.navigationBar.sizeToFit() }
        }
      }

      private func attributes(as style: UIFont.TextStyle) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [:]
        attributes[.foregroundColor] = theme.barContent.map { UIColor($0) }
        attributes[.font] = theme.titleFont.map { font in
          // The size before the user's setting, which the metrics then apply.
          let size = UIFont.preferredFont(
            forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
          ).pointSize
          // iOS stops enlarging the small title, which has a bar of fixed height.
          let largest = style == .headline ? size * 1.25 : .greatestFiniteMagnitude
          return UIFontMetrics(forTextStyle: style).scaledFont(for: font.withSize(size), maximumPointSize: largest)
        }
        return attributes
      }
    }
  }
#endif
#endif
