import Foundation

/// The first letters of the first and the last word, such as `AL` for "Ada King Lovelace".
func initials(of name: String) -> String {
  let words = name.split(whereSeparator: \.isWhitespace)
  let ends = words.count > 1 ? [words[0], words[words.count - 1]] : words
  return ends.compactMap(\.first).map { $0.uppercased() }.joined()
}
