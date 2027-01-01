import XCTest

@testable import HyperNative

#if os(macOS)
  import AppKit
  import SwiftUI
#endif

/// The same as words.test.ts, WordsTest.kt and words_test.dart. With XCTest for the reason in MacSheetTests.
@MainActor final class WordsTests: XCTestCase {
  private let server = FakeServer()
  private let german = Words {
    $0.unreachable = "Der Server ist nicht erreichbar."
    $0.discard = "Verwerfen"
    $0.cancel = "Abbrechen"
    $0.timeLeft = "Verbleibende Zeit"
    $0.choose = "Auswählen"
    $0.remove = { "\($0) entfernen" }
  }

  private func serve(_ content: String) {
    server.on("GET /", #"<app href="/home"/>"#)
    server.on("GET /home", "<screen title=\"Home\">\(content)</screen>")
  }

  /// The message after the server went away.
  private func messageWithoutServer(_ app: HyperApp) async throws -> String? {
    server.isDown = true
    defer { server.isDown = false }
    let screen = try XCTUnwrap(app.visibleScreen)
    await app.perform(try Element.parse(Data(#"<button post="/do"/>"#.utf8)), on: screen)
    return screen.errorMessage
  }

  func testAMessageIsTheApps() async throws {
    serve("<text>Hi</text>")
    let app = HyperAppTests.app(server)
    app.words = german
    await app.start()
    let message = try await messageWithoutServer(app)
    XCTAssertEqual(message, "Der Server ist nicht erreichbar.")
  }

  func testWhatIsLeftOutIsEnglish() async throws {
    serve(#"<button id="copy" copy="K7"/>"#)
    let app = HyperAppTests.app(server)
    app.words = german
    await app.start()
    let screen = try XCTUnwrap(app.visibleScreen)
    await app.tap(try XCTUnwrap(screen.content?.first { $0.id == "copy" }), on: screen)
    XCTAssertEqual(app.message?.text, "Copied")
    XCTAssertEqual(german.retry, "Try again")
    XCTAssertEqual([1, 3].map(german.suggestions), ["1 suggestion", "3 suggestions"])
  }

  func testAButtonOfAQuestionIsTheApps() async throws {
    let form = """
      <form guard="Sure?"><text-field id="name" name="name"/></form><button id="close" close="sheet"/>
      <button id="delete" delete="/draft" guard="screen"/><button id="own" post="/do" confirm="Sure?" confirm-label="Yes"/>
      """
    serve(#"<button id="edit" get="/edit" open="sheet"/>"#)
    server.on("GET /edit", "<screen title=\"Edit\">\(form)</screen>")
    let app = HyperAppTests.app(server)
    app.words = german
    await app.start()
    func tap(_ id: String, _ app: HyperApp) async throws {
      let screen = try XCTUnwrap(app.visibleScreen)
      await app.tap(try XCTUnwrap(screen.content?.first { $0.id == id }), on: screen)
    }
    func type(_ app: HyperApp) throws {
      let screen = try XCTUnwrap(app.visibleScreen)
      app.enter("Zoe", into: try XCTUnwrap(screen.content?.first { $0.id == "name" }), on: screen)
    }
    try await tap("edit", app)
    try type(app)
    for (id, button) in [("close", "Verwerfen"), ("delete", "Verwerfen"), ("own", "Yes")] {
      try await tap(id, app)
      XCTAssertEqual(app.visibleScreen?.confirming?.question?.button, button)
      app.visibleScreen?.confirming = nil
    }
    #if os(macOS)
      serve(form)
      let shown = try await show(view(german))
      try type(shown)
      try await tap("delete", shown)
      await wait { self.window?.attachedSheet != nil }
      let titles = Set(buttons(in: window?.attachedSheet?.contentView).map(\.title))
      XCTAssertTrue(titles.isSuperset(of: ["Verwerfen", "Abbrechen"]), "\(titles)")
      shown.visibleScreen?.confirming = nil
      await wait { self.window?.attachedSheet == nil }
    #endif
  }

  func testALabelThatIsOnlyReadAloudIsTheApps() async throws {
    #if os(macOS)
      serve(
        """
        <column><countdown seconds="90"/><countdown seconds="90" label="Hold"/>
        <multi-picker name="m" value="a"><option value="a" label="Milch"/></multi-picker></column>
        """)
      _ = try await show(view(german))
      for label in ["Verbleibende Zeit", "Hold", "Milch entfernen"] { XCTAssertTrue(labels.contains(label), label) }
      XCTAssertFalse(labels.contains("Time left"))
    #endif
    let words = Words { $0.duration = { "\($0) h \($1) min \($2) s" } }
    XCTAssertEqual([90, 3723].map { TimeLeft($0).spoken(words) }, ["0 h 1 min 30 s", "1 h 2 min 0 s"])
  }

  #if os(macOS)
    func testNewWordsShowWithoutLosingWhatWasTyped() async throws {
      serve(#"<column><text-field id="name" name="name" label="Name"/><date-field name="day" label="Day"/></column>"#)
      let app = try await show(view(Words()))
      XCTAssertTrue(labels.contains("Day, Choose"))
      let screen = try XCTUnwrap(app.visibleScreen)
      let field = try XCTUnwrap(screen.content?.first { $0.id == "name" })
      app.enter("Zoe", into: field, on: screen)
      host?.rootView = view(german)
      await wait { self.labels.contains("Day, Auswählen") }
      XCTAssertTrue(app.visibleScreen === screen)
      XCTAssertEqual(app.value(of: field, on: screen), "Zoe")
      XCTAssertEqual(server.requests, ["GET /", "GET /home"])
      let message = try await messageWithoutServer(app)
      XCTAssertEqual(message, "Der Server ist nicht erreichbar.")
      screen.errorMessage = nil
      await wait { self.window?.attachedSheet == nil }
    }

    // MARK: A window

    private let controller = HyperController()
    private var window: NSWindow?
    private var host: NSHostingView<HyperView>?

    override func tearDown() async throws { window?.close() }

    private func view(_ words: Words) -> HyperView {
      HyperView(
        url: URL(string: "https://words.test/")!, registry: Registry(), words: words, controller: controller, transport: server)
    }

    private func show(_ view: HyperView) async throws -> HyperApp {
      NSApplication.shared.setActivationPolicy(.accessory)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 500, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: view)
      host.sizingOptions = []
      window.contentView = host
      window.orderFront(nil)
      (self.window, self.host) = (window, host)
      // SwiftUI describes its views only to a screen reader.
      NSApplication.shared.accessibilitySetValue(true as NSNumber, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
      await wait { self.controller.app?.visibleScreen?.content != nil }
      for _ in 0..<5 { await turn() }
      return try XCTUnwrap(controller.app)
    }

    /// What a screen reader can say of the page.
    private var labels: [String] { host.map { ControlViewTests.Reachable(object: $0).all.compactMap(\.label) } ?? [] }

    private func buttons(in view: NSView?) -> [NSButton] {
      (view as? NSButton).map { [$0] } ?? view?.subviews.flatMap { buttons(in: $0) } ?? []
    }

    private func wait(line: UInt = #line, _ isDone: () -> Bool) async {
      for _ in 0..<100 where !isDone() { await turn() }
      XCTAssertTrue(isDone(), line: line)
    }

    /// Lets the views draw, since no app is running here.
    private func draw() { RunLoop.main.run(until: .now + 0.03) }
    private func turn() async {
      draw()
      try? await Task.sleep(for: .milliseconds(20))
    }
  #endif
}
