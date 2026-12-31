#if os(iOS) || os(macOS)
  import SwiftUI

  /// Keeps a sheet with unsaved changes open when the user swipes it down, and asks first.
  /// A sheet on the Mac only closes through the app, which asks by itself.
  struct GuardedSheet: ViewModifier {
    let layer: Layer
    @Environment(HyperApp.self) private var app

    func body(content: Content) -> some View {
    #if os(iOS)
      let isGuarded = app.guardQuestion(closing: layer.stack.flatMap(\.screens)) != nil
      content
        .interactiveDismissDisabled(isGuarded)
        .background {
          DismissAttempt {
            if let parent = layer.parent, parent.presented === layer { app.dismiss(over: parent) }
          }
        }
    #else
      content
    #endif
    }
  }

#if os(iOS)
  /// SwiftUI can refuse a swipe, but does not say that there was one. UIKit does.
  private struct DismissAttempt: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
      controller.listener.action = action
      controller.listen()
    }

    final class Controller: UIViewController {
      let listener = Listener()

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        listen()
      }

      func listen() {
        var top: UIViewController = self
        while let parent = top.parent { top = parent }
        guard top.presentingViewController != nil, let sheet = top.presentationController,
          sheet.delegate !== listener
        else { return }
        listener.original = sheet.delegate
        sheet.delegate = listener
      }
    }

    /// Passes everything on to SwiftUI's own delegate.
    final class Listener: NSObject, UISheetPresentationControllerDelegate {
      var action: () -> Void = {}
      nonisolated(unsafe) weak var original: (any UIAdaptivePresentationControllerDelegate)?

      func presentationControllerDidAttemptToDismiss(_ controller: UIPresentationController) {
        // While an alert is still closing, SwiftUI would drop the next one.
        if controller.presentedViewController.presentedViewController == nil { action() }
        original?.presentationControllerDidAttemptToDismiss?(controller)
      }

      nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
      }
      nonisolated override func forwardingTarget(for selector: Selector!) -> Any? { original }
    }
  }
#endif
#endif
