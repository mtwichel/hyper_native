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
    children.filter { $0.tag == "option" }.map(\.asOption)
  }
  private var asOption: Option { Option(value: self["value"] ?? "", label: self["label"] ?? self["value"] ?? "") }

  /// The element of an option, if it has a request.
  func control(of option: Option) -> Element? {
    children.first { $0.tag == "option" && $0.request != nil && $0.asOption == option }
  }

  /// Whether a text field asks the server for its options while the user types.
  var fetchesSuggestions: Bool { tag == "text-field" && request?.method == "GET" && self["target"] == "this" }

  /// The first few options that fit what was typed. Those from a `get` were chosen by the server.
  func suggestions(for text: String) -> [Option] {
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
    let options = children.filter { $0.tag == "option" && !$0.isDisabled }.map(\.asOption)
    return Array((fetchesSuggestions ? options : options.filter { $0.contains(text) }).prefix(5))
  }

  /// What an input sends under its name: one value, or for a `multi-picker` any number. It holds one on each line.
  func values(of value: String) -> [String] {
    tag == "multi-picker" ? value.split(separator: "\n").map(String.init) : [value]
  }

  /// Whether the user may choose an option of a picker, or take it back, while the picker holds `value`.
  func allows(_ option: String, in value: String) -> Bool {
    if children.first(where: { $0.tag == "option" && $0["value"] == option })?.isDisabled == true { return false }
    let chosen = values(of: value)
    let isFull = self["max"].flatMap { Int($0) }.map { chosen.count >= $0 } ?? false
    return tag != "multi-picker" || chosen.contains(option) || !isFull
  }

  /// What a picker holds after a tap on an option. Nil if that changes nothing.
  func toggling(_ option: String, in value: String) -> String? {
    guard allows(option, in: value) else { return nil }
    if tag != "multi-picker" { return option == value ? nil : option }
    let chosen = values(of: value)
    return (chosen.contains(option) ? chosen.filter { $0 != option } : chosen + [option]).joined(separator: "\n")
  }

  /// The names and values that a request has for an input. With a `marker`, a `multi-picker` says that it was
  /// there, even if it is empty.
  func sent(as name: String, value: String) -> [(name: String, value: String)] {
    let marker = tag == "multi-picker" ? self["marker"] ?? "" : ""
    return (marker.isEmpty ? [] : [(marker, "true")]) + values(of: value).map { (name, $0) }
  }

  /// What the user typed, if it may be added to a `multi-picker` as a value of their own.
  func customValue(_ text: String, chosen: [String]) -> String? {
    let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let known = options.flatMap { [$0.value, $0.label] } + chosen
    let isKnown = known.contains { $0.caseInsensitiveCompare(typed) == .orderedSame }
    return self["custom"] == "true" && !typed.isEmpty && !isKnown ? typed : nil
  }
}
