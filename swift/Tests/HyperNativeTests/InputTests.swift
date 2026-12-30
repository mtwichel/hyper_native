import Foundation
import Testing

@testable import HyperNative

struct InputTests {
  @Test func maximumLength() {
    #expect("abcd".limited(to: nil, after: "") == "abcd")
    #expect("abcd".limited(to: 3, after: "") == "abc")
    #expect("xabc".limited(to: 3, after: "abc") == "abc")
    #expect("abcd".limited(to: 3, after: "abcde") == "abcd")
    #expect("ab\u{1F600}".limited(to: 3, after: "") == "ab")
  }

  @Test func localDatesAndTimes() throws {
    let samples: [(DateKind, String, String)] = [
      (.date, "2028-02-29", "2028-02-29"), (.time, "08:05:30", "08:05"), (.datetime, "2027-01-10T18:00", "2027-01-10T18:00"),
    ]
    for (kind, text, expected) in samples { #expect(kind.format(try #require(kind.parse(text))) == expected) }
    for text in ["2027-02-30", "10/01/2027", "", "2027-01-10T18:00", nil] { #expect(DateKind.date.parse(text) == nil) }
    #expect(DateKind.time.parse("24:00") == nil)
    #expect(DateKind(name: "nope") == .date)
  }

  @Test func nowIsTheUsersClockWithinTheLimits() throws {
    let clock = try #require(DateKind.datetime.parse("2027-01-10T23:30"))
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    func now(_ kind: DateKind, max: String? = nil) -> String {
      kind.now(in: kind.range(min: nil, max: max), clock: clock, timeZone: tokyo)
    }
    #expect(now(.datetime) == "2027-01-11T08:30")
    #expect(now(.date) == "2027-01-11")
    #expect(now(.time, max: "07:00") == "07:00")
  }
}
