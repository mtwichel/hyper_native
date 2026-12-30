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
}
