import Foundation

/// One tag from the server.
public struct Element: Sendable {
  public let tag: String
  public internal(set) var attributes: [String: String]
  public internal(set) var children: [Element]
  public internal(set) var text: String

  /// Different for every element ever parsed, so state kept under it (a draft, a
  /// running request) goes away when the server replaces the element.
  let uid: Int

  /// The tag of plain words among the markup inside a `text`, where their order matters.
  static let words = "#text"

  public subscript(name: String) -> String? { attributes[name] }
  public var id: String? { attributes["id"] }

  /// This element and everything inside it.
  func contains(where predicate: (Element) -> Bool) -> Bool {
    predicate(self) || children.contains { $0.contains(where: predicate) }
  }

  func first(where predicate: (Element) -> Bool) -> Element? {
    if predicate(self) { return self }
    for child in children {
      if let found = child.first(where: predicate) { return found }
    }
    return nil
  }
}

extension Element {
  /// What is inside an `empty`: whatever comes before the first button takes the icon's place, and the rest
  /// goes below the words.
  var emptyParts: (picture: [Element], actions: [Element]) {
    let start = children.firstIndex { [$0].drawn.first?.tag == "button" } ?? children.endIndex
    let picture = Array(children[..<start])
    return (picture.drawn.isEmpty ? [] : picture, Array(children[start...]))
  }
}

extension Element {
  struct ParseError: Error {
    let message: String
  }

  static func parse(_ data: Data) throws -> Element {
    let builder = TreeBuilder()
    let parser = XMLParser(data: data)
    parser.delegate = builder
    guard parser.parse(), let root = builder.root else {
      let reason = parser.parserError?.localizedDescription ?? "The document is empty."
      throw ParseError(message: "Line \(parser.lineNumber): \(reason)")
    }
    return root
  }
}

private final class TreeBuilder: NSObject, XMLParserDelegate {
  private(set) var root: Element?
  private var open: [Element] = []

  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes: [String: String]
  ) {
    keepWords()
    open.append(Element(tag: name, attributes: attributes, children: [], text: "", uid: .nextUID()))
  }

  /// Whether the innermost open element is inside a `text`, where even the space around words counts.
  private var isInText: Bool { open.dropLast().contains { $0.tag == "text" } }

  /// Inside a `text`, turns what was read since the last tag into an element of its own.
  private func keepWords() {
    guard let last = open.last, !last.text.isEmpty, isInText || last.tag == "text" else { return }
    open[open.count - 1].text = ""
    open[open.count - 1].children.append(
      Element(tag: Element.words, attributes: [:], children: [], text: last.text, uid: .nextUID()))
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    open[open.count - 1].text += string
  }

  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if !open[open.count - 1].children.isEmpty { keepWords() }
    let isInText = isInText
    var element = open.removeLast()
    if !isInText { element.text = element.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    if element.tag == "text" { element.trimWords() }
    if open.isEmpty {
      root = element
    } else {
      open[open.count - 1].children.append(element)
    }
  }
}

extension Element {
  /// Drops the space at both ends of a `text`, and keeps what is between its parts.
  fileprivate mutating func trimWords() {
    if let first = children.first, first.tag == Element.words {
      children[0].text = String(first.text.drop { $0.isWhitespace })
    }
    if let last = children.last, last.tag == Element.words {
      children[children.count - 1].text = String(last.text.reversed().drop { $0.isWhitespace }.reversed())
    }
    children.removeAll { $0.tag == Element.words && $0.text.isEmpty }
  }
}

extension Int {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var lastUID = 0

  fileprivate static func nextUID() -> Int {
    lock.withLock {
      lastUID += 1
      return lastUID
    }
  }
}
