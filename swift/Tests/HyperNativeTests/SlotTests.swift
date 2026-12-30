import Foundation
import Testing

@testable import HyperNative

struct SlotTests {
  private func parse(_ xml: String) throws -> Element { try Element.parse(Data(xml.utf8)) }

  @Test func aSlotGivesWayToWhatIsInIt() throws {
    var list = try parse("<list><item/><slot id='s'/><item/></list>")
    #expect(list.children.keyed.map(\.key) == ["item/0", "item/2"])

    list.apply(update: try parse("<update target='#s' swap='inner'><text/><section id='x'/></update>"))
    #expect(list.children.keyed.map(\.key) == ["item/0", "#s/text/0", "#x", "item/2"])
    list.apply(update: try parse("<update target='#s' swap='append'><slot><text/></slot></update>"))
    #expect(list.children.keyed.map(\.key) == ["item/0", "#s/text/0", "#x", "#s/slot/2/text/0", "item/2"])

    list.apply(update: try parse("<update target='#s' swap='inner'/>"))
    #expect(list.children.keyed.map(\.key) == ["item/0", "item/2"])
  }

  @Test func theDefaultSwapReplacesTheSlotItself() throws {
    var list = try parse("<list><slot id='s'/></list>")
    #expect(list.apply(update: try parse("<update target='#s'><text/></update>")))
    #expect(!list.apply(update: try parse("<update target='#s' swap='inner'/>")))
  }

  @Test func aSectionWithNothingToShowIsLeftOut() throws {
    #expect(try parse("<section><slot id='s'/></section>").isEmptySection)
    #expect(try !parse("<section header='A'><slot id='s'/></section>").isEmptySection)
    #expect(try !parse("<section><slot id='s'><text/></slot></section>").isEmptySection)
  }
}
