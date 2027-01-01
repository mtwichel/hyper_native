import Foundation

/// Something that the device tells the user later, without the server.
struct Reminder: Equatable {
  let id: String
  let at: Date
  let title: String
  let message: String?
  /// What a tap opens.
  let link: String?

  /// From a control with `remind`. Nil if something is missing, or the time has passed.
  init?(_ element: Element, from base: URL, now: Date) {
    guard let id = element["remind"], !id.isEmpty, let title = element["remind-title"], !title.isEmpty,
      let at = element["remind-at"].flatMap(Self.date), at > now
    else { return nil }
    (self.id, self.at, self.title) = (id, at, title)
    message = element["remind-message"]
    link = element["remind-open"].flatMap { URL(string: $0, relativeTo: base)?.absoluteString }
  }

  /// An instant, such as `2027-05-03T18:40:00Z`, maybe with parts of a second.
  private static func date(_ text: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    if let date = formatter.date(from: text) { return date }
    formatter.formatOptions.insert(.withFractionalSeconds)
    return formatter.date(from: text)
  }
}

enum ReminderPermission: String {
  case granted, denied
  /// The app was built without it, or the reminder makes no sense.
  case unavailable
}

/// Where the reminders are kept, which is the system. Tests replace it.
@MainActor
protocol ReminderCenter: AnyObject {
  /// Asks the user, unless they have decided already.
  func allow() async -> ReminderPermission
  /// Takes the place of one with the same id.
  func set(_ reminder: Reminder) async
  func remove(_ id: String)
  func removeAll()
}
