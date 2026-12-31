import Foundation
import Testing

@testable import HyperNative

struct NestedTests {
  private let handlesTaps: (String) -> Bool? = { ["button": true, "menu": true, "item": false, "text": false, "row": false][$0] }

  private func parse(_ xml: String) throws -> Element { try Element.parse(Data(xml.utf8)) }

  @Test(arguments: [
    ("<item get='/a'/>", false),
    ("<item><row><button label='A'/></row></item>", true),
    ("<item><row><text get='/a'>A</text></row></item>", true),
    ("<item><menu label='A'/></item>", true),
    ("<item><swipe-actions><button label='A'/></swipe-actions></item>", false),
    ("<item><new><fallback><button label='A'/></fallback></new></item>", true),
    ("<item><fallback><button label='A'/></fallback></item>", false),
    ("<card><banner title='A'><button label='B'/></banner></card>", true),
    ("<card><chip>A</chip><image src='/a'/></card>", false),
    ("<card><chip get='/a'>A</chip></card>", true),
    ("<card><image src='/a' zoom='true'/></card>", true),
    ("<card><video src='/a'/></card>", true),
    ("<card><video src='/a' controls='none'/></card>", false),
    ("<card><text>Read <b>the <link get='/a'>terms</link></b></text></card>", true),
  ])
  func findsControlsInside(_ xml: String, _ expected: Bool) throws {
    #expect(try parse(xml).holdsControl(handlesTaps) == expected)
  }

  @Test func theOuterControlIsNamedAfterWhatItShows() throws {
    #expect(try parse("<item title='Zoe' detail='2 km'/>").spokenName(handlesTaps) == "Zoe, 2 km")
    #expect(try parse("<row><text>Zoe</text><text get='/a'>All</text><button label='Accept'/></row>").spokenName(handlesTaps) == "Zoe")
    #expect(try parse("<banner title='Expired' message='Add one.'><button label='Add'/></banner>").spokenName(handlesTaps) == "Expired, Add one.")
    #expect(try parse("<card><text>Read <b>the <link get='/a'>terms</link></b>.</text></card>").spokenName(handlesTaps) == "Read the terms.")
  }
}
