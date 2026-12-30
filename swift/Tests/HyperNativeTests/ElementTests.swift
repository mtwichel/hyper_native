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

  @Test func anythingElseIsTrimmedAsBefore() throws {
    let text = try Element.parse(Data("<text> a  b\n</text>".utf8))
    #expect(text.text == "a  b" && text.children.isEmpty)
    let column = try Element.parse(Data("<column>\n <badge> New </badge> loose <divider/></column>".utf8))
    #expect(outline(column) == "[column [badge New][divider ]]")
    #expect(column.text == "loose")
  }
}
