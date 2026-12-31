#if os(iOS) || os(macOS)
  import SwiftUI

  /// The words of a `text` that has markup in it: `b`, `i`, `s`, `code` and `link`. Any other tag shows only its words.
  struct InlineText: View {
    let node: Node
    let style: Font.TextStyle
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
      // The system's font has a monospaced one to go with it. An app's own may not.
      let code = node.theme.bodyFont.map { _ in Font.system(size: node.theme.size(of: style, at: size), design: .monospaced) }
      let (words, links) = Self.words(of: node.element, code: code)
      // Taps on a link arrive as an address, so each has one that says which it is.
      return Text(words)
        .environment(
          \.openURL,
          OpenURLAction { [links] url in
            guard let index = Int(url.lastPathComponent), links.indices.contains(index) else { return .discarded }
            Node(element: links[index], screen: node.screen, app: node.app, registry: node.registry).perform()
            return .handled
          })
    }

    static func words(of element: Element, code: Font? = nil) -> (AttributedString, links: [Element]) {
      var links: [Element] = []
      let words = words(of: element, style: [], code: code, link: nil, links: &links)
      return (words, links)
    }

    private static func words(
      of element: Element, style: InlinePresentationIntent, code: Font?, link: Int?, isDisabled: Bool = false, links: inout [Element]
    ) -> AttributedString {
      var (style, link) = (style, link)
      let isDisabled = isDisabled || (element.tag == "link" && element.isDisabled)
      switch element.tag {
      case "b": style.insert(.stronglyEmphasized)
      case "i": style.insert(.emphasized)
      case "s": style.insert(.strikethrough)
      case "code": style.insert(.code)
      case "link" where element.isTappable && !element.isDisabled:
        link = links.count
        links.append(element)
      default: break
      }
      guard !element.children.isEmpty else {
        var words = AttributedString(element.text)
        if !style.isEmpty { words.inlinePresentationIntent = style }
        if style.contains(.code), let code { words.font = code }
        if isDisabled { words.foregroundColor = .secondary }
        if let link {
          words.link = URL(string: "hyper-link:/\(link)")
          words.underlineStyle = .single
        }
        return words
      }
      return element.children.reduce(into: AttributedString()) {
        $0 += Self.words(of: $1, style: style, code: code, link: link, isDisabled: isDisabled, links: &links)
      }
    }
  }
#endif
