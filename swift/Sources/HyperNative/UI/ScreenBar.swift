#if os(iOS) || os(macOS)
  import SwiftUI

  extension Element {
    /// A screen without its bar, where a pushed one has nothing to go back with but the swipe.
    var hidesBar: Bool { self["bar"] == "hidden" }

    /// Whether what a screen begins with is a picture that goes up to the top of the display. A search has its
    /// place in the bar, which then stays as it is.
    var reachesTop: Bool {
      guard hidesBar || (self["bar"] == "overlay" && !children.contains { $0.tag == "search" }), let first = children.listParts().first, case .content = first.kind else {
        return false
      }
      return first.elements.first?.element.tag == "image"
    }
  }

  #if os(iOS)
    /// What `bar` on a `<screen>` asks for. The Mac's window keeps its toolbar.
    struct ScreenBar: ViewModifier {
      let screen: Screen
      let isPushed: Bool
      @Environment(HyperApp.self) private var app

      func body(content: Content) -> some View {
        let isHidden = screen.content?.hidesBar == true
        content
          .toolbarVisibility(isHidden ? .hidden : .automatic, for: .navigationBar)
          .background {
            if isHidden, isPushed { SwipeBack(screen: screen, app: app).accessibilityHidden(true) }
          }
          .accessibilityAction(.escape) {
            if isPushed { app.pop(screen) } else { app.closeSheet(with: screen) }
          }
      }
    }

    /// The bar while a picture is behind it.
    struct BarOverPicture: ViewModifier {
      let title: String?
      /// Whether the picture is still behind the bar.
      let isOver: Bool
      let isActive: Bool
      @Environment(\.registry) private var registry
      @Environment(\.colorScheme) private var scheme

      func body(content: Content) -> some View {
        content
          .toolbarBackground(background, for: .navigationBar)
          .toolbar {
            // The buttons can be read on a picture, but not the title.
            if isActive, let title {
              ToolbarItem(placement: .principal) {
                Text(title).font(font).foregroundStyle(registry?.theme.barContent?.fixed(in: scheme) ?? .primary).lineLimit(1).opacity(isOver ? 0 : 1).animation(.default, value: isOver)
                  .accessibilityAddTraits(.isHeader)
              }
            }
          }
      }

      /// Since iOS 26 every button has a glass of its own. Before, only a bar can give them one.
      private var background: Visibility {
        // A colored bar is UIKit's.
        guard isActive, registry?.theme.bar == nil else { return .automatic }
        if #available(iOS 26, *), isOver { return .hidden }
        return .visible
      }

      private var font: Font {
        registry?.theme.titleFont.map { Font($0.withSize(17) as CTFont) } ?? .headline
      }
    }

    /// Keeps the status bar readable when rows pass under it, and leaves a picture as it is.
    struct TopEdge: ViewModifier {
      let isOver: Bool
      /// Whether a bar is there, or nothing passes under the status bar.
      let isClear: Bool

      func body(content: Content) -> some View {
        if #available(iOS 26, *) {
          content.scrollEdgeEffectHidden(isOver, for: .top)
        } else {
          content.overlay(alignment: .top) {
            if !isOver, !isClear { Color.clear.frame(height: 0).background(.bar, ignoresSafeAreaEdges: .top) }
          }
        }
      }
    }

    /// Lets a picture out of the rounded row that a list draws it in.
    struct Unclipped: UIViewRepresentable {
      func makeUIView(context: Context) -> Marker { Marker() }
      func updateUIView(_ marker: Marker, context: Context) { marker.unclip() }

      final class Marker: UIView {
        override func didMoveToWindow() {
          super.didMoveToWindow()
          unclip()
        }

        override func layoutSubviews() {
          super.layoutSubviews()
          unclip()
        }

        func unclip() {
          var view = superview
          while let current = view, !(current is UIScrollView) {
            current.clipsToBounds = false
            view = current.superview
          }
        }
      }
    }

    /// UIKit turns the swipe off along with the bar.
    private struct SwipeBack: UIViewControllerRepresentable {
      let screen: Screen
      let app: HyperApp

      func makeUIViewController(context: Context) -> Finder { Finder(screen: screen, app: app) }
      func updateUIViewController(_ finder: Finder, context: Context) {}

      final class Finder: UIViewController {
        private let screen: Screen
        private let app: HyperApp
        private var permits: [Permit] = []

        init(screen: Screen, app: HyperApp) {
          self.screen = screen
          self.app = app
          super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func viewDidAppear(_ animated: Bool) {
          super.viewDidAppear(animated)
          guard permits.isEmpty, let navigation = navigationController else { return }
          var swipes = [navigation.interactivePopGestureRecognizer]
          if #available(iOS 26, *) { swipes.append(navigation.interactiveContentPopGestureRecognizer) }
          permits = swipes.compactMap(\.self).map { swipe in Permit(swipe) { [weak self] in self?.mayGoBack() == true } }
        }

        override func viewWillDisappear(_ animated: Bool) {
          super.viewWillDisappear(animated)
          giveBack()
        }

        // Also when only this view goes, since the server has brought the bar back.
        override func didMove(toParent parent: UIViewController?) {
          super.didMove(toParent: parent)
          if parent == nil { giveBack() }
        }

        private func giveBack() {
          for permit in permits { permit.giveBack() }
          permits = []
        }

        private func mayGoBack() -> Bool {
          guard app.visibleScreen === screen else { return false }
          if app.guardQuestion(closing: [screen]) == nil { return true }
          app.pop(screen)
          return false
        }
      }

      /// Lets a swipe from the edge begin, and leaves everything else to UIKit.
      private final class Permit: NSObject, UIGestureRecognizerDelegate {
        private weak var swipe: UIGestureRecognizer?
        private weak var original: (any UIGestureRecognizerDelegate)?
        private let mayBegin: () -> Bool

        init(_ swipe: UIGestureRecognizer, mayBegin: @escaping () -> Bool) {
          self.swipe = swipe
          original = swipe.delegate
          self.mayBegin = mayBegin
          super.init()
          swipe.delegate = self
        }

        func giveBack() {
          if swipe?.delegate === self { swipe?.delegate = original }
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
          // One of them begins anywhere, where it would take the swipes of what is there.
          guard let view = gesture.view else { return false }
          let x = touch.location(in: view).x
          return (view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? view.bounds.width - x : x) < 30
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { mayBegin() }

        // UIKit's own questions would get the answer that a hidden bar means no swipe.
        override func responds(to selector: Selector!) -> Bool {
          super.responds(to: selector)
            || (!NSStringFromSelector(selector).hasPrefix("_") && original?.responds(to: selector) == true)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? { original }
      }
    }
  #endif
#endif
