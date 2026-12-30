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
}
