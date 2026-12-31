import Foundation
import Testing

@testable import HyperNative

/// The same rules as choices.test.ts, ChoicesTest.kt and choices_test.dart.
@Suite struct ChoicesTests {
  private func parse(_ xml: String) throws -> Element { try Element.parse(Data(xml.utf8)) }
  private let options = #"<option value="a"/><option value="b"/><option value="c"/><option value="off" disabled="true"/>"#

  @Test func aTapOnAnOptionChoosesItUnlessItIsDisabledOrThereAreEnough() throws {
    let one = try parse("<picker>\(options)</picker>")
    #expect(["b", "a", "off"].map { one.toggling($0, in: "a") } == ["b", nil, nil])
    let many = try parse("<multi-picker max=\"2\">\(options)</multi-picker>")
    #expect(many.toggling("b", in: "a") == "a\nb")
    #expect(many.toggling("a", in: "a\nb") == "b")
    #expect(many.toggling("c", in: "a\nb") == nil)
    #expect(["a", "c", "off"].map { many.allows($0, in: "a\noff") } == [true, false, false])
    let search = try parse(#"<text-field><option value="Lisbon"/><option value="Lima" disabled="true"/></text-field>"#)
    #expect(search.suggestions(for: "li").map(\.value) == ["Lisbon"])
  }
}
