import Foundation
import Testing

@testable import HyperNative

struct ListPartTests {
  private func parse(_ xml: String) throws -> Element { try Element.parse(Data(xml.utf8)) }

  /// Each part as its kind and the keys in it.
  private func summary(_ screen: Element) -> [String] {
    screen.children.listParts().map { part in
      let kind =
        switch part.kind {
        case .content: "content"
        case .cards: "cards"
        case .rows: "rows"
        }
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
      "content #header", "content text/2", "rows list/3/item/0 list/3/item/1", "rows list/3/#a/item/0", "rows list/3/item/3",
      "content text/4",
    ])
  }

  @Test func aFormOrSlotAroundAListIsTakenApart() throws {
    let screen = try parse(
      "<screen><form id='f' get='/a' trigger='every 5s'><text/><slot id='s'><list id='l'><item/></list></slot></form><form><text/></form></screen>")
    #expect(summary(screen) == ["content #f/text/0", "rows #f/#l/item/0", "content form/1/text/0"])
    #expect(screen.children.takenApart().map(\.id) == ["f", "l", nil])
  }

  @Test func whatIsBesideAListIsTheSameWithoutOne() throws {
    func keys(_ quiz: String) throws -> [String] {
      summary(try parse("<screen><form><text/>\(quiz)<text/></form><text/></screen>")).filter { $0.hasPrefix("content") && !$0.hasSuffix("#quiz") }
    }
    let list = try keys("<list id='quiz'><item/></list>")
    #expect(list == ["content form/0/text/0", "content form/0/text/2", "content text/1"])
    #expect(try keys("<text id='quiz'/>") == list)
  }

  @Test func whatPollsBesideAListIsFoundAtAnyDepth() throws {
    let screen = try parse(
      "<screen><column id='a' get='/a' trigger='every 5s'><text id='b' get='/b' trigger='every 5s'/></column><list><item id='c' get='/c' trigger='every 5s'/></list></screen>")
    #expect(screen.children.listParts().polling.map(\.id) == ["a", "b"])
  }

  @Test func aScreenIsPlainIfAllItsListsAre() throws {
    func isPlain(_ xml: String) throws -> Bool { try parse("<screen>\(xml)</screen>").children.isPlain }
    #expect(try isPlain("<text/><form><slot><list style='plain'/></slot></form><list style='plain'/>"))
    #expect(try !isPlain("<list style='plain'/><list/>"))
    #expect(try !isPlain("<text/>"))
  }

  @Test func aPictureReachesTheTopOnlyIfTheBarLetsIt() throws {
    func reachesTop(_ bar: String, _ xml: String) throws -> Bool { try parse("<screen \(bar)>\(xml)</screen>").reachesTop }
    for bar in ["bar='hidden'", "bar='overlay'"] {
      #expect(try reachesTop(bar, "<toolbar/><form><slot><image/></slot></form><list/>"))
      #expect(try !reachesTop(bar, "<text/><image/>"))
      #expect(try !reachesTop(bar, "<list><item/></list><image/>"))
    }
    #expect(try !reachesTop("", "<image/>"))
    #expect(try !reachesTop("bar='overlay'", "<search/><image/>"))
  }

  @Test func aGridHasCardsOfItsOwn() throws {
    let screen = try parse(
      "<screen><text/><form id='f'><grid id='g'><card/><slot id='s'><card/></slot></grid></form><list><item/></list></screen>")
    #expect(summary(screen) == ["content text/0", "cards #f/#g/card/0 #f/#g/#s/card/0", "rows list/2/item/0"])
    #expect(screen.children.takenApart().map(\.id) == ["f", "g", nil])
  }

  @Test func aGridHasAsManyColumnsAsFit() throws {
    let grid = Grid(try parse("<grid/>"))
    #expect([0, 331, 332, 700].map { grid.columns(in: $0, textScale: 1) } == [1, 1, 2, 4])
    #expect(grid.columns(in: 700, textScale: 2) == 2)
    #expect(Grid(try parse("<grid min-item-width='100' spacing='0'/>")).columns(in: 700, textScale: 1) == 7)
    #expect(Grid(try parse("<grid min-item-width='900'/>")).columns(in: 700, textScale: 1) == 1)
  }

  @Test func aListInAColumnDoesNotCount() throws {
    #expect(try !parse("<column><list/></column>").holdsList())
    #expect(try parse("<slot><form><list/></form></slot>").holdsList())
  }
}
