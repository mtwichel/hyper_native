import Foundation
import Testing

@testable import HyperNative

/// Shows the parts of an element, with every space.
private func outline(_ element: Element) -> String {
  guard element.tag != Element.words else { return element.text }
  return "[\(element.tag) \(element.children.isEmpty ? element.text : element.children.map(outline).joined())]"
}

@Suite struct ElementTests {
  @Test func markupInTextKeepsItsOrderAndSpaces() throws {
    let xml = """
      <text>
        By <b> continuing</b> you <i>really <b>do</b></i> <link get="/terms">Ter<i>ms</i></link> &lt;b&gt;.
      </text>
      """
    let text = try Element.parse(Data(xml.utf8))
    #expect(outline(text) == "[text By [b  continuing] you [i really [b do]] [link Ter[i ms]] <b>.]")
    #expect(text.children.first { $0.tag == "link" }?.isTappable == true)
  }

  #if os(iOS) || os(macOS)
    @MainActor @Test func marksInTextCombineAndAnUnknownOneShowsItsWords() throws {
      let xml = #"<text>Use <code>a <b>b</b></code>, <s>not <link get="/c">c<code>d</code></link></s><link get="/e"><s>e</s></link> <nope>f</nope></text>"#
      let (words, links) = InlineText.words(of: try Element.parse(Data(xml.utf8)), code: .body)
      #expect(String(words.characters) == "Use a b, not cde f")
      #expect(links.map { $0["get"] } == ["/c", "/e"])
      func parts(_ matches: (AttributedString.Runs.Run) -> Bool) -> String {
        words.runs.filter(matches).map { String(words[$0.range].characters) }.joined(separator: "|")
      }
      #expect(parts { $0.inlinePresentationIntent?.contains(.code) == true } == "a |b|d")
      #expect(parts { $0.font != nil } == "a |b|d")
      #expect(parts { $0.inlinePresentationIntent == [.code, .stronglyEmphasized] } == "b")
      #expect(parts { $0.inlinePresentationIntent?.contains(.strikethrough) == true } == "not |c|d|e")
      #expect(parts { $0.inlinePresentationIntent?.contains(.strikethrough) == true && $0.link != nil } == "c|d|e")
    }
  #endif

  @Test func anythingElseIsTrimmedAsBefore() throws {
    let text = try Element.parse(Data("<text> a  b\n</text>".utf8))
    #expect(text.text == "a  b" && text.children.isEmpty)
    let column = try Element.parse(Data("<column>\n <badge> New </badge> loose <divider/></column>".utf8))
    #expect(outline(column) == "[column [badge New][divider ]]")
    #expect(column.text == "loose")
  }

  @Test func whatComesBeforeTheFirstButtonTakesTheIconsPlace() throws {
    func parts(_ xml: String) throws -> [[String]] {
      let parts = try Element.parse(Data("<empty>\(xml)</empty>".utf8)).emptyParts
      return [parts.picture.map(\.tag), parts.actions.map(\.tag)]
    }
    #expect(try parts("<art/><button/><text>or</text><button/>") == [["art"], ["button", "text", "button"]])
    #expect(try parts("<image/>") == [["image"], []])
    #expect(try parts("") == [[], []])
  }
}
