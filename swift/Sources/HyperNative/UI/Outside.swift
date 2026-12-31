#if os(iOS) || os(macOS)
  import SwiftUI

  /// What the system does for the app.
  @MainActor
  enum Outside {
    /// As an address, it gets a preview, and apps that only take links.
    private static func shared(_ text: String) -> Any {
      (text.wholeMatch(of: /https?:\/\/\S+/) == nil ? nil : URL(string: text)) ?? text
    }

  #if os(iOS)
    static func open(_ url: URL) async -> Bool { await UIApplication.shared.open(url) }

    static func copy(_ text: String) { UIPasteboard.general.string = text }

    static func share(_ text: String) {
      guard let presenter = topController else { return }
      let sheet = UIActivityViewController(activityItems: [shared(text)], applicationActivities: nil)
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
  #else
    static func open(_ url: URL) async -> Bool { NSWorkspace.shared.open(url) }

    static func copy(_ text: String) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    }

    static func share(_ text: String) {
      guard let window, let view = window.contentView else { return }
      // Where the click was, since nothing else says which control it is for.
      let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
      let place = view.bounds.contains(point) ? point : CGPoint(x: view.bounds.midX, y: view.bounds.midY)
      NSSharingServicePicker(items: [shared(text)])
        .show(relativeTo: CGRect(origin: place, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
    }

    /// A sheet is a window too, and has the keyboard while it is open.
    static var window: NSWindow? { NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible } }
  #endif
  }
#endif
