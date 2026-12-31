#if os(iOS) || os(macOS)
  import UserNotifications

  /// Reminders as local notifications. A tap has the same `path` as a notification from the server.
  @MainActor
  final class SystemReminders: ReminderCenter {
    /// Leaves the app's other notifications alone.
    private static let prefix = "hyper."
    /// Only when it is used, since a process that is no app has none.
    private var center: UNUserNotificationCenter { .current() }

    func allow() async -> ReminderPermission {
      if await status() == .notDetermined { _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound]) }
      return switch await status() {
      case .denied, .notDetermined: .denied
      default: .granted
      }
    }

    private func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }

    func set(_ reminder: Reminder) async {
      let content = UNMutableNotificationContent()
      content.title = reminder.title
      content.body = reminder.message ?? ""
      content.sound = .default
      if let link = reminder.link { content.userInfo = ["path": link] }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .gmt
      // An instant, so that it stays right in another time zone.
      let parts = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: reminder.at)
      let id = Self.prefix + reminder.id
      center.removeDeliveredNotifications(withIdentifiers: [id])
      try? await center.add(
        UNNotificationRequest(
          identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    func remove(_ id: String) { remove([Self.prefix + id]) }

    func removeAll() {
      Task {
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let shown = await center.deliveredNotifications().map(\.request.identifier)
        remove((pending + shown).filter { $0.hasPrefix(Self.prefix) })
      }
    }

    private func remove(_ ids: [String]) {
      center.removePendingNotificationRequests(withIdentifiers: ids)
      center.removeDeliveredNotifications(withIdentifiers: ids)
    }
  }
#endif
