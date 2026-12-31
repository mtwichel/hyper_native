import Foundation
import Testing

#if os(iOS) || os(macOS)
  import SwiftUI
#endif

@testable import HyperNative

/// "The theme" in docs/protocol.md. ServerThemeTest.kt, server_theme_test.dart and theme.test.ts have the same tests.
@MainActor
final class ServerThemeTests {
  let server = FakeServer()
  let storage = MemoryStorage()
  lazy var app = newApp()

  init() {
    server.on("GET /", "<app href=\"/home\" theme=\"/theme\"/>")
    server.on("GET /home", "<screen title=\"Home\"/>")
    server.on("POST /out", "<app href=\"/home\"/>")
    theme("#112233")
  }

  func theme(_ accent: String) {
    server.on(
      "GET /theme", "<theme><color name=\"accent\" value=\"\(accent)\" dark=\"#AABBCC\"/></theme>",
      headers: ["ETag": "\"\(accent)\""])
  }
  func newApp() -> HyperApp { HyperAppTests.app(server, cache: ScreenCache(storage: storage)) }
  /// As if the process had ended.
  func restart() async {
    app = newApp()
    await start()
  }
  func start() async {
    await app.start()
    await settled()
  }
  func settled() async { try? await Task.sleep(for: .milliseconds(30)) }
  var accent: UInt32? { app.theme.colors["accent"]?.light }
  var asked: [String] { server.requests.filter { $0.hasPrefix("GET /theme") } }

  @Test func theThemeIsFetchedAndSaved() async {
    await start()
    #expect(app.theme.colors == ["accent": .init(light: 0x112233, dark: 0xAABBCC)])
    server.isDown = true
    await restart()
    #expect(app.shellError != nil)
    #expect(accent == 0x112233)
  }

  @Test func theSavedOneShowsUntilANewOneArrives() async {
    await start()
    theme("#445566")
    var before: UInt32?
    server.during("GET /") { before = self.accent }
    await restart()
    #expect(before == 0x112233)
    #expect(accent == 0x445566)
    await restart()
    #expect(asked == ["GET /theme", "GET /theme", "GET /theme 304"])
    #expect(accent == 0x445566)
  }

  @Test func aNewThemeReplacesTheLastOneWhole() async {
    await start()
    server.on("GET /theme", "<theme><color name=\"row\" value=\"#010203\"/></theme>")
    await restart()
    #expect(app.theme.colors == ["row": .init(light: 0x010203, dark: 0x010203)])
  }

  @Test func aBadAnswerChangesNothing() async {
    await start()
    for (xml, status) in [("", 500), ("<app href=\"/sign-in\"/>", 401), ("<screen/>", 200), ("<theme>", 200)] {
      server.on("GET /theme", xml, status: status)
      await restart()
      #expect(accent == 0x112233, "\(xml)")
      #expect(app.visibleScreen?.title == "Home")
    }
  }

  @Test func aShellWithoutAThemeGoesBackToTheAppsOwn() async {
    await start()
    await app.perform(try! Element.parse(Data("<button post=\"/out\"/>".utf8)), on: app.visibleScreen!)
    #expect(app.theme == ServerTheme())
    #expect(storage.files["theme.json"] == nil)
  }

  @Test func anAnswerForAnEarlierShellIsDropped() async {
    server.during("GET /theme") {
      await self.app.perform(try! Element.parse(Data("<button post=\"/out\"/>".utf8)), on: self.app.visibleScreen!)
    }
    await start()
    #expect(app.theme == ServerTheme())
    #expect(storage.files["theme.json"] == nil)
  }

  @Test func aThemeOnAnotherServerIsNotFetched() async {
    server.on("GET /", "<app href=\"/home\" theme=\"http://other.test/theme\"/>")
    await start()
    #expect(asked.isEmpty)
  }

  @Test func aColorThatCanNotBeReadIsLeftOut() throws {
    let xml = """
      <theme>
        <color name="accent" value="red"/><color name="row" value="#12345"/><color name="danger" value="#+12345"/>
        <color name="warning" value="#123456" dark="black"/><color value="#123456"/><color name="success" value="#00fF00"/>
      </theme>
      """
    let theme = ServerTheme(try Element.parse(Data(xml.utf8)))
    #expect(theme.colors == ["success": .init(light: 0x00FF00, dark: 0x00FF00)])
  }

  #if os(iOS) || os(macOS)
    @Test func whatTheServerLeavesOutStaysAsTheAppHasIt() throws {
      let xml = "<theme><color name=\"accent\" value=\"#ff0000\"/></theme>"
      let own = Theme(accent: .brown, background: .mint)
      let theme = own.merging(ServerTheme(try Element.parse(Data(xml.utf8))))
      #expect(theme.background == .mint)
      #expect(theme.row == nil)
      let accent = try #require(theme.accent).resolve(in: .init())
      #expect(accent.red > 0.99 && accent.green < 0.01)
      #expect(own.merging(ServerTheme()).accent == .brown)
      #expect(theme.onAccent == nil)
    }

    @Test func theBarsColorsComeAsAPair() throws {
      func merged(_ colors: String) throws -> Theme {
        Theme(bar: .brown, onBar: .mint).merging(ServerTheme(try Element.parse(Data("<theme>\(colors)</theme>".utf8))))
      }
      let bar = "<color name=\"bar\" value=\"#ffff00\"/>"
      let onBar = "<color name=\"on-bar\" value=\"#ff0000\"/>"
      #expect(try merged("").onBar == .mint)
      // The app's own goes with its own bar.
      #expect(try #require(merged(bar).barContent).resolve(in: .init()).red < 0.01)
      let both = try merged(bar + onBar)
      #expect(try #require(both.barContent).resolve(in: .init()).red > 0.99)
      #expect(try #require(both.bar).resolve(in: .init()).green > 0.99)
      #expect(try merged(onBar).bar == .brown)
    }

    @Test func textOnTheServersAccentCanBeRead() throws {
      let xml = "<theme><color name=\"accent\" value=\"#ffff00\" dark=\"#000080\"/></theme>"
      let theme = Theme(accent: .brown, onAccent: .mint).merging(ServerTheme(try Element.parse(Data(xml.utf8))))
      var dark = EnvironmentValues()
      dark.colorScheme = .dark
      #expect(try #require(theme.onAccent).resolve(in: .init()).red < 0.01)
      #expect(try #require(theme.onAccent).resolve(in: dark).red > 0.99)
    }
  #endif
}
