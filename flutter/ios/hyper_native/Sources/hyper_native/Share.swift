import UIKit

/// Opens the share sheet with a text, an address or both. False if there is nothing to open it on.
func share(_ arguments: [String: Any]) -> Bool {
  var items: [Any] = []
  if let text = arguments["text"] as? String {
    let isAddress = text.range(of: "^https?://\\S+$", options: .regularExpression) != nil
    let link = isAddress ? URL(string: text) : nil
    items.append(link ?? text)
  }
  if let url = (arguments["url"] as? String).flatMap({ URL(string: $0) }) { items.append(url) }
  guard !items.isEmpty, let presenter = topController else { return false }
  if let subject = arguments["subject"] as? String { items[0] = Titled(item: items[0], subject: subject) }
  let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
  // On iPad it needs a place to come from, and nothing says where the tap was.
  sheet.popoverPresentationController?.sourceView = presenter.view
  sheet.popoverPresentationController?.sourceRect = CGRect(
    x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
  sheet.popoverPresentationController?.permittedArrowDirections = []
  presenter.present(sheet, animated: true)
  return true
}

private var topController: UIViewController? {
  let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
  let windows = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []
  var controller = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
  while let next = controller?.presentedViewController, !next.isBeingDismissed { controller = next }
  return controller
}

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
