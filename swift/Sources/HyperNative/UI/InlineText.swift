#if os(iOS) || os(macOS)
  import SwiftUI

  /// The words of a `text` that has markup in it: `b`, `i` and `link`. Any other tag shows only its words.
  struct InlineText: View {
    let node: Node

    var body: some View {
      var links: [Element] = []
      let words = Self.words(of: node.element, style: [], link: nil, links: &links)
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

    private static func words(
      of element: Element, style: InlinePresentationIntent, link: Int?, links: inout [Element]
    ) -> AttributedString {
      var (style, link) = (style, link)
      switch element.tag {
      case "b": style.insert(.stronglyEmphasized)
      case "i": style.insert(.emphasized)
      case "link" where element.isTappable:
        link = links.count
        links.append(element)
      default: break
      }
      guard !element.children.isEmpty else {
        var words = AttributedString(element.text)
        if !style.isEmpty { words.inlinePresentationIntent = style }
        if let link {
          words.link = URL(string: "hyper-link:/\(link)")
          words.underlineStyle = .single
        }
        return words
      }
      return element.children.reduce(into: AttributedString()) {
        $0 += Self.words(of: $1, style: style, link: link, links: &links)
      }
    }
  }
#endif
