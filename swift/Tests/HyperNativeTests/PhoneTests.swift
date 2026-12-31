import Foundation
import Testing

@testable import HyperNative

/// PhoneTest.kt, phone_test.dart and phone.test.ts have the same, with the same cases.
struct PhoneTests {
  private struct Cases: Decodable {
    let typed, shown: [[String]]
  }
  private let cases: Cases

  init() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..")
    cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: root.appending(path: "web/test/phone-cases.json").standardized))
  }

  @Test func aNumberIsFormattedForItsCountryAndSentInOneForm() {
    for row in cases.typed {
      let (country, marked, looks, sent) = (row[0], row[1], row[2], row[3])
      let text = marked.replacing("|", with: "")
      let result = Phone.format(text, cursor: marked.prefix { $0 != "|" }.utf16.count, country: country)
      #expect(result.text.prefix(result.cursor) + "|" + result.text.dropFirst(result.cursor) == looks)
      #expect(Phone.sent(text, country: country) == sent)
      #expect(Phone.sent(sent, country: country) == sent)
    }
  }

  @Test func aNumberFromTheServerLooksAsPeopleInTheCountryWriteIt() {
    for row in cases.shown {
      #expect(Phone.shown(row[1], country: row[0]) == row[2])
      #expect(Phone.sent(row[2], country: row[0]) == row[1])
    }
  }

  @Test func noEditLosesOrMovesADigit() {
    var seed = 7
    func random(_ below: Int) -> Int {
      seed = seed * 48271 % 2_147_483_647
      return seed % below
    }
    let pieces = ["0", "1", "2", "5", "7", "9", "44", "+", "+1", " ", "-", "(0)", "a", "555-0123", "\u{665}"]
    for country in ["US", "GB", "DE", "BR", "JP", "AU", "XX", ""] {
      var (text, cursor) = ("", 0)
      /// What was typed, never formatted.
      var plain = ""
      for _ in 0..<500 {
        // Mostly at the cursor, as when typing fast.
        var start = random(4) > 0 ? cursor : random(text.count + 1)
        var end = start
        if random(3) == 0 {
          if random(2) > 0 { start = max(0, start - 1) } else { end = min(text.count, start + random(6)) }
        }
        let added = random(4) > 0 ? pieces[random(pieces.count)] : ""
        let (from, to) = (Phone.digits(text.prefix(start)).count, Phone.digits(text.prefix(end)).count)
        plain = Phone.digits(plain.prefix(from) + added + plain.dropFirst(to))
        let typed = String(text.prefix(start) + added + text.dropFirst(end))
        let result = Phone.format(typed, cursor: start + added.count, country: country)
        #expect(Phone.digits(result.text) == plain, "\(country) \(typed)")
        #expect(Phone.digits(result.text.prefix(result.cursor)) == Phone.digits(typed.prefix(start + added.count)))
        #expect(Phone.format(result.text, cursor: result.cursor, country: country).text == result.text)
        (text, cursor) = plain.count > 18 ? ("", 0) : result
        if text.isEmpty { plain = "" }
      }
    }
  }
}
