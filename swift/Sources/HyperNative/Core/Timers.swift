import Foundation

/// When something on a screen is due.
struct ScreenTimer: Equatable {
  let after: Double
  let at: Date
  var isDone = false
}

extension Element {
  /// How many seconds after it arrived a `<countdown>`, or a control with `trigger="after 20s"`, is due.
  var delay: Double? {
    if tag == "countdown" { return self["seconds"].flatMap(Double.init).flatMap { (0...1e9).contains($0) ? $0 : nil } }
    return if case .after(let seconds) = trigger { seconds } else { nil }
  }
}

/// Those of one screen, by the `uid` of their elements.
struct ScreenTimers: Equatable {
  private var all: [Int: ScreenTimer] = [:]

  subscript(uid: Int) -> ScreenTimer? { all[uid] }

  /// Starts the time of what has just arrived, and forgets what has gone. The rest goes on, unless the
  /// server gave it another time. `known` tags are drawn, so their `<fallback>` is not.
  func tracking(_ content: Element?, at now: Date, known: Set<String>) -> ScreenTimers {
    var timers = ScreenTimers()
    func visit(_ element: Element) {
      if let after = element.delay {
        let old = all[element.uid]
        timers.all[element.uid] = old?.after == after ? old : ScreenTimer(after: after, at: now + after)
      }
      for child in element.children where child.tag != "fallback" || !known.contains(element.tag) { visit(child) }
    }
    if let content { visit(content) }
    return timers
  }

  /// How many seconds until the next one is due. Nil if none is left.
  func untilDue(at now: Date) -> Double? {
    all.values.filter { !$0.isDone }.map { max(0, $0.at.timeIntervalSince(now)) }.min()
  }

  /// Those that are due now, each only once.
  mutating func takeDue(at now: Date) -> [Int] {
    let due = all.filter { !$0.value.isDone && $0.value.at <= now }.sorted { $0.value.at < $1.value.at }.map(\.key)
    for uid in due { all[uid]?.isDone = true }
    return due
  }
}

/// What a `<countdown>` shows.
struct TimeLeft: Equatable {
  /// Whole seconds, so that it says 1 until the end.
  let seconds: Int

  init(_ time: Double) { seconds = max(0, Int((time - 0.05).rounded(.up))) }

  private var hours: Int { seconds / 3600 }
  private var minutes: Int { seconds / 60 % 60 }

  /// Such as `1:30`, `0:05` or `1:02:03`.
  var clock: String {
    func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
    return (hours > 0 ? "\(hours):\(two(minutes))" : "\(minutes)") + ":" + two(seconds % 60)
  }

  /// The same to read aloud, such as `1 minute 30 seconds`. With hours, the seconds don't matter.
  var spoken: String {
    let parts = [(hours, "hour"), (minutes, "minute"), (hours > 0 ? 0 : seconds % 60, "second")]
    let words = parts.filter { $0.0 > 0 }.map { "\($0) \($1)\($0 == 1 ? "" : "s")" }
    return words.isEmpty ? "0 seconds" : words.joined(separator: " ")
  }
}
