import Foundation
import Testing
@testable import HyperNative

@MainActor struct OpenSectionsTests {
  private let sections = OpenSections()

  private func section(_ attributes: String, _ content: String = "") throws -> Element {
    try Element.parse(Data("<section collapsible='true' \(attributes)>\(content)</section>".utf8))
  }

  @Test func theServerSaysHowASectionStarts() throws {
    #expect(!sections.isOpen(try section("header='A'")))
    #expect(sections.isOpen(try section("header='A' expanded='true'")))
    #expect(sections.isOpen(try section("")))
    #expect(sections.isOpen(try Element.parse(Data("<section header='A'/>".utf8))))
  }

  @Test func theUsersChoiceHoldsForTheSameSectionByItsIDOrHeader() throws {
    sections.toggle(try section("header='A'"))
    #expect(sections.isOpen(try section("header='A'")))
    #expect(!sections.isOpen(try section("header='B'")))
    sections.toggle(try section("id='s' header='C' expanded='true'"))
    #expect(!sections.isOpen(try section("id='s' header='New name' expanded='true'")))
  }

  @Test func anErrorOpensASectionWhichThenStaysOpen() throws {
    func field(_ error: String) throws -> Element {
      try section("header='A'", "<column><text-field name='a' \(error)/></column>")
    }
    let first = try field("error='Too short'")
    #expect(sections.isOpen(first))
    sections.toggle(first)
    #expect(!sections.isOpen(first))
    #expect(sections.isOpen(try field("error='Too short'")))
    #expect(sections.isOpen(try field("")))
  }
}
