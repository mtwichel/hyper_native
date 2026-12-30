import Foundation

/// What a `date-field` asks for. Its values are as on a wall clock, with no time zone:
/// `2027-01-10`, `18:00` or `2027-01-10T18:00`.
enum DateKind: String {
  case date, time, datetime

  init(name: String?) { self = name.flatMap(DateKind.init) ?? .date }

  /// Dates here are in GMT, where every hour exists.
  private static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }()

  /// A time is on the first day of 1970. Nil if `text` is something else.
  func parse(_ text: String?) -> Date? {
    guard let text else { return nil }
    let whole =
      switch self {
      case .date: "\(text)T00:00"
      case .time: "1970-01-01T\(text)"
      case .datetime: text
      }
    guard let match = whole.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(?::\d\d(?:\.\d+)?)?/) else { return nil }
    let parts = DateComponents(
      year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: Int(match.4), minute: Int(match.5))
    // Such as the 30th of February.
    guard parts.isValidDate(in: Self.calendar) else { return nil }
    return Self.calendar.date(from: parts)
  }

  func format(_ value: Date, in timeZone: TimeZone = .gmt) -> String {
    var calendar = Self.calendar
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: value)
    func digits(_ number: Int?, _ length: Int = 2) -> String {
      let text = String(number ?? 0)
      return String(repeating: "0", count: max(0, length - text.count)) + text
    }
    let date = "\(digits(parts.year, 4))-\(digits(parts.month))-\(digits(parts.day))"
    let time = "\(digits(parts.hour)):\(digits(parts.minute))"
    return switch self {
    case .date: date
    case .time: time
    case .datetime: "\(date)T\(time)"
    }
  }

  func range(min: String?, max: String?) -> ClosedRange<Date> {
    let low = parse(min) ?? .distantPast
    return low...Swift.max(low, parse(max) ?? .distantFuture)
  }

  /// What the user's clock says, or the closest value in `range`.
  func now(in range: ClosedRange<Date>, clock: Date = .now, timeZone: TimeZone = .current) -> String {
    let now = parse(format(clock, in: timeZone)) ?? clock
    return format(min(max(now, range.lowerBound), range.upperBound))
  }
}
