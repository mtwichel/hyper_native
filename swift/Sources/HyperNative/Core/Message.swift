import Foundation

/// Something to tell the user briefly, over whatever is on screen.
struct Message: Identifiable, Equatable {
  enum Tone: String {
    case accent, secondary, success, warning, danger
  }

  let id = UUID()
  let text: String
  var tone: Tone?

  init(_ text: String, tone: Tone? = nil) {
    self.text = text
    self.tone = tone
  }

  /// Reads `Nav-Message`: maybe a tone, and then percent-encoded text.
  init?(header: String?) {
    let header = header?.trimmingCharacters(in: .whitespaces) ?? ""
    let parts = header.split(separator: " ", maxSplits: 1)
    let tone = parts.count == 2 ? Tone(rawValue: String(parts[0])) : nil
    let text = tone == nil ? header : parts[1].trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return nil }
    // Text that isn't encoded is still better than nothing.
    self.init(text.removingPercentEncoding ?? text, tone: tone)
  }
}

/// What to ask before a control runs.
struct Question {
  let title: String
  let message: String?
  /// Nil if the client has to name it.
  let button: String?
}

extension Element {
  var question: Question? {
    let title = attributes["confirm-title"] ?? ""
    guard let text = attributes["confirm"] ?? attributes["confirm-title"] else { return nil }
    return Question(
      title: title.isEmpty ? text : title,
      message: title.isEmpty || attributes["confirm"] == nil ? nil : text,
      button: attributes["confirm-label"] ?? attributes["label"])
  }
}

extension HTTPURLResponse {
  /// Whether a response without markup still says what should happen.
  var navigates: Bool {
    ["Nav-Close", "Nav-Tab", "Nav-Open", "Nav-Message"].contains { value(forHTTPHeaderField: $0) != nil }
  }
}
