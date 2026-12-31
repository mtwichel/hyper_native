import Foundation

/// When something on a screen is due.
struct ScreenTimer: Equatable {
  let after: Double
  let at: Date
  var isDone = false
}

extension Element {
  /// How many seconds after it arrived a control with `trigger="after 20s"` is due.
  var delay: Double? {
    if case .after(let seconds) = trigger { seconds } else { nil }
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
