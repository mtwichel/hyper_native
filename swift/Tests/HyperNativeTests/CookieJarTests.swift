import Foundation
import Testing

@testable import HyperNative

/// The same rules as CookieJarTest.kt and cookie_jar_test.dart, in the same order.
struct CookieJarTests {
  private final class Clock: @unchecked Sendable { var seconds = 1000.0 }

  private let clock = Clock()
  private let file = URL.temporaryDirectory.appending(path: "\(UUID()).json")
  private let jar: CookieJar
  private let shop = "https://shop.test/a/b"

  init() { jar = Self.open(file, clock) }

  private static func open(_ file: URL, _ clock: Clock) -> CookieJar {
    CookieJar(file: file) { Date(timeIntervalSince1970: clock.seconds) }
  }

  private func store(_ headers: String..., from url: String? = nil) {
    jar.store(headers, from: URL(string: url ?? shop)!)
  }
  private func sent(_ url: String? = nil) -> String? { jar.header(for: URL(string: url ?? shop)!) }

  @Test func theLastValueCountsAndOthersStay() {
    store("a=1", "b=x=y; HttpOnly", "a=2")
    #expect(sent() == "a=2; b=x=y")
    #expect(sent("https://other.test/") == nil)
  }

  @Test func aPathCoversOnlyWhatIsUnderIt() {
    store("root=1; Path=/", "deep=1; Path=/a/b", "default=1")
    #expect(sent() == "deep=1; default=1; root=1")
    #expect(sent("https://shop.test/a/bc") == "default=1; root=1")
    #expect(sent("https://shop.test") == "root=1")
  }

  @Test func aDomainCoversWhatIsUnderItButNotOthers() {
    let api = "https://api.test.example/"
    store("own=1; Path=/", "all=1; Path=/; Domain=.Test.example", from: api)
    store("bad=1; Domain=other.example", "worse=1; Domain=est.example", from: api)
    #expect(sent(api) == "own=1; all=1")
    #expect(sent("https://www.test.example/") == "all=1")
    #expect(sent("https://best.example/") == nil)
  }

  @Test func aSecureCookieNeedsHttps() {
    store("s=1; Path=/; Secure")
    store("t=1; Path=/; Secure", from: "http://shop.test/")
    #expect(sent() == "s=1")
    #expect(sent("http://shop.test/") == nil)
  }

  @Test func cookiesExpire() {
    store(
      "a=1; Max-Age=10; Expires=Wed, 21 Oct 2015 07:28:00 GMT", "b=1; Expires=Thu, 01 Jan 1970 00:20:00 GMT", "c=1")
    #expect(sent() == "a=1; b=1; c=1")
    clock.seconds += 10
    #expect(sent() == "b=1; c=1")
    clock.seconds = 1200
    #expect(sent() == "c=1")
    store("c=; Max-Age=0")
    #expect(sent() == nil)
  }

  @Test func onlyCookiesWithAnEndOutliveTheProcess() throws {
    store("kept=ü\"; Max-Age=10", "session=1")
    let next = Self.open(file, clock)
    #expect(next.header(for: URL(string: shop)!) == "kept=ü\"")
    next.clear()
    #expect(Self.open(file, clock).header(for: URL(string: shop)!) == nil)
    try "{broken".write(to: file, atomically: true, encoding: .utf8)
    #expect(Self.open(file, clock).header(for: URL(string: shop)!) == nil)
  }

  @Test func cookiesThatArriveAsOneHeaderAreSplit() throws {
    let header = "a=1; Expires=Wed, 21 Oct 2099 07:28:00 GMT; Path=/, b=2, c=3; Path=/"
    jar.store(
      try #require(
        HTTPURLResponse(
          url: URL(string: shop)!, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": header])))
    #expect(sent() == "b=2; a=1; c=3")
  }
}
