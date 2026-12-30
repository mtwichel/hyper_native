import Foundation

struct Option: Equatable {
  let value: String
  let label: String

  func contains(_ text: String) -> Bool {
    let text = text.trimmingCharacters(in: .whitespaces)
    return text.isEmpty || [label, value].contains { $0.range(of: text, options: .caseInsensitive) != nil }
  }
}

extension Element {
  var options: [Option] {
    children.filter { $0.tag == "option" }.map { Option(value: $0["value"] ?? "", label: $0["label"] ?? $0["value"] ?? "") }
  }

  /// Whether a text field asks the server for its options while the user types.
  var fetchesSuggestions: Bool { tag == "text-field" && request?.method == "GET" && self["target"] == "this" }

  /// The first few options that fit what was typed. Those from a `get` were chosen by the server.
  func suggestions(for text: String) -> [Option] {
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
    return Array((fetchesSuggestions ? options : options.filter { $0.contains(text) }).prefix(5))
  }

  /// What an input sends under its name: one value, or for a `multi-picker` any number. It holds one on each line.
  func values(of value: String) -> [String] {
    tag == "multi-picker" ? value.split(separator: "\n").map(String.init) : [value]
  }

  /// What the user typed, if it may be added to a `multi-picker` as a value of their own.
  func customValue(_ text: String, chosen: [String]) -> String? {
    let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let known = options.flatMap { [$0.value, $0.label] } + chosen
    let isKnown = known.contains { $0.caseInsensitiveCompare(typed) == .orderedSame }
    return self["custom"] == "true" && !typed.isEmpty && !isKnown ? typed : nil
  }
}
