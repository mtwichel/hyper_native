#if os(iOS) || os(macOS)
  import SwiftUI

  /// What the system does for the app.
  @MainActor
  enum Outside {
  #if os(iOS)
    static func open(_ url: URL) async -> Bool { await UIApplication.shared.open(url) }

    static func copy(_ text: String) { UIPasteboard.general.string = text }

    static func share(_ shared: Shared) {
      guard let presenter = topController else { return }
      var items = shared.items
      if let subject = shared.subject { items[0] = Titled(item: items[0], subject: subject) }
      let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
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

    static func share(_ shared: Shared) {
      guard let window, let view = window.contentView else { return }
      // Where the click was, since nothing else says which control it is for.
      let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
      let place = view.bounds.contains(point) ? point : CGPoint(x: view.bounds.midX, y: view.bounds.midY)
      let picker = NSSharingServicePicker(items: shared.items)
      subject = shared.subject.map(Subject.init)
      picker.delegate = subject
      picker.show(relativeTo: CGRect(origin: place, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
    }

    /// Kept here, since the picker doesn't.
    private static var subject: Subject?

    /// A sheet is a window too, and has the keyboard while it is open.
    static var window: NSWindow? { NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible } }
  #endif
  }

  #if os(iOS)
    /// Something to share that has a subject.
    private final class Titled: NSObject, UIActivityItemSource {
      private let item: Any
      private let subject: String
      init(item: Any, subject: String) { (self.item, self.subject) = (item, subject) }

      func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { item }
      func activityViewController(
        _ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?
      ) -> Any? { item }
      func activityViewController(
        _ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?
      ) -> String { subject }
    }
  #else
    private final class Subject: NSObject, NSSharingServicePickerDelegate {
      private let text: String
      init(_ text: String) { self.text = text }

      func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        service?.subject = text
      }
    }
  #endif
#endif
