import Flutter
import UserNotifications

/// Reminders as local notifications. Their ids start with `hyper.`, which leaves the app's other ones alone.
final class Reminders {
  private static let prefix = "hyper."
  private let channel: FlutterMethodChannel
  private var center: UNUserNotificationCenter { .current() }
  /// A tap from before there was anyone to tell, and whether there is now.
  private var tapped: String?
  private var isListening = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.hypernative/reminders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "listen":
      isListening = true
      result(tapped)
      tapped = nil
    case "allow": allow(result)
    case "set": set(arguments, result)
    case "remove":
      if let id = arguments["id"] as? String { remove([Self.prefix + id]) }
      result(nil)
    case "removeAll":
      removeAll()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func allow(_ result: @escaping FlutterResult) {
    // The system asks only if the user hasn't decided yet.
    center.requestAuthorization(options: [.alert, .badge, .sound]) { isGranted, _ in
      DispatchQueue.main.async { result(isGranted ? "granted" : "denied") }
    }
  }

  private func set(_ reminder: [String: Any], _ result: @escaping FlutterResult) {
    guard let id = reminder["id"] as? String, let at = reminder["at"] as? NSNumber else { return result(nil) }
    let content = UNMutableNotificationContent()
    content.title = reminder["title"] as? String ?? ""
    content.body = reminder["message"] as? String ?? ""
    content.sound = .default
    if let link = reminder["link"] as? String { content.userInfo = ["path": link] }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    // An instant, so that it stays right in another time zone.
    let parts = calendar.dateComponents(
      [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second],
      from: Date(timeIntervalSince1970: at.doubleValue / 1000))
    let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    center.removeDeliveredNotifications(withIdentifiers: [Self.prefix + id])
    center.add(UNNotificationRequest(identifier: Self.prefix + id, content: content, trigger: trigger)) { _ in
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func remove(_ ids: [String]) {
    center.removePendingNotificationRequests(withIdentifiers: ids)
    center.removeDeliveredNotifications(withIdentifiers: ids)
  }

  private func removeAll() {
    center.getPendingNotificationRequests { requests in
      self.remove(requests.map(\.identifier).filter { $0.hasPrefix(Self.prefix) })
    }
    center.getDeliveredNotifications { notifications in
      self.remove(notifications.map(\.request.identifier).filter { $0.hasPrefix(Self.prefix) })
    }
  }

  static func owns(_ notification: UNNotification) -> Bool { notification.request.identifier.hasPrefix(prefix) }

  func open(_ notification: UNNotification) {
    guard let link = notification.request.content.userInfo["path"] as? String else { return }
    if isListening { channel.invokeMethod("open", arguments: link) } else { tapped = link }
  }
}
