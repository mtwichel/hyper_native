import Foundation
import Testing

@testable import HyperNative

struct ListPartTests {
  private func parse(_ xml: String) throws -> Element { try Element.parse(Data(xml.utf8)) }

  /// Each part as its kind and the keys in it.
  private func summary(_ screen: Element) -> [String] {
    screen.children.listParts.map { part in
      let kind = if case .content = part.kind { "content" } else { "rows" }
      return "\(kind) \(part.elements.map(\.key).joined(separator: " "))"
    }
  }

  @Test func whatIsAroundAListIsNotARow() throws {
    let screen = try parse(
      """
      <screen><toolbar/><column id='header'/><text/>
        <list><item/><item/><section id='a'><item/></section><item/></list>
        <text/></screen>
      """)
    #expect(summary(screen) == [
      "content #header text/2", "rows list/3/item/0 list/3/item/1", "rows list/3/#a/item/0", "rows list/3/item/3",
      "content text/4",
    ])
  }

  @Test func aFormOrSlotAroundAListIsTakenApart() throws {
    let screen = try parse(
      "<screen><form id='f' get='/a' trigger='every 5s'><text/><slot id='s'><list id='l'><item/></list></slot></form><form><text/></form></screen>")
    #expect(summary(screen) == ["content #f/text/0", "rows #f/#l/item/0", "content form/1"])
    #expect(screen.children.takenApart.map(\.id) == ["f", "l"])
  }

  @Test func aListInAColumnDoesNotCount() throws {
    #expect(try !parse("<column><list/></column>").holdsList)
    #expect(try parse("<slot><form><list/></form></slot>").holdsList)
  }
}
