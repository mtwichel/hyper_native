#if os(iOS)
  import UIKit

  /// What the system does for the app.
  @MainActor
  enum Outside {
    static func share(_ text: String) {
      guard let presenter = topController else { return }
      // As an address, it gets a preview, and apps that only take links.
      let url = text.wholeMatch(of: /https?:\/\/\S+/) == nil ? nil : URL(string: text)
      let sheet = UIActivityViewController(activityItems: [url ?? text], applicationActivities: nil)
      // On iPad it needs a place to come from, and nothing says where the tap was.
      sheet.popoverPresentationController?.sourceView = presenter.view
      sheet.popoverPresentationController?.sourceRect = CGRect(
        x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
      sheet.popoverPresentationController?.permittedArrowDirections = []
      presenter.present(sheet, animated: true)
    }

    static var window: UIWindow? {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow
    }

    /// The one on top of every sheet.
    private static var topController: UIViewController? {
      var controller = window?.rootViewController
      while let next = controller?.presentedViewController, !next.isBeingDismissed { controller = next }
      return controller
    }
  }
#endif
