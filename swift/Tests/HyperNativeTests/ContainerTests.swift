// Catalyst has no windows without an app.
#if os(macOS) || (os(iOS) && !targetEnvironment(macCatalyst))
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// Draws real screens in a window. With XCTest, for the reason in `MacSheetTests`.
  @MainActor final class ContainerTests: XCTestCase {
    /// What the views on the screen have done.
    @MainActor final class Record {
      var started: [String] = []
      var heights: [String: CGFloat] = [:]
      var offsets: [String: CGFloat] = [:]
    }

    /// Native state of its own, as a playing video has.
    private struct Player: View {
      final class Playback {
        init(_ name: String, _ record: Record) { MainActor.assumeIsolated { record.started.append(name) } }
      }
      let name: String
      let record: Record
      @State private var playback: Playback?

      var body: some View {
        Color.yellow.frame(height: 60)
          .onAppear { if playback == nil { playback = Playback(name, record) } }
          .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { record.offsets[name] = $0 }
      }
    }

    private struct Words: View {
      let node: Node
      let record: Record

      var body: some View {
        Text(node.string("text") ?? "").font(.title2)
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { record.heights[node.string("name") ?? ""] = $0 }
      }
    }

    private let server = FakeServer()
    private let record = Record()
    private var close: () -> Void = {}

    override func tearDown() async throws { close() }

    private func open(_ content: String) async throws -> HyperApp {
      server.on("GET /", "<app href='/home'/>")
      server.on("GET /home", "<screen title='Home'>\(content)</screen>")
      server.on("GET /question", "<list id='quiz'><item title='Answer'/></list>")
      server.on("GET /explanation", "<text id='quiz'>Because</text>")
      let record = record
      var registry = Registry()
      registry.component("player") { Player(name: $0.string("name") ?? "", record: record) }
      registry.component("words") { Words(node: $0, record: record) }
      let controller = HyperController()
      let view = HyperView(
        url: URL(string: "https://container-\(UUID().uuidString).test/")!, registry: registry, controller: controller, transport: server)
      #if os(macOS)
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 400, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        // Else the window shrinks to its content.
        hosting.sizingOptions = []
        window.contentView = hosting
        window.orderFront(nil)
        close = { window.close() }
      #else
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 700))
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        close = { window.isHidden = true }
      #endif
      for _ in 0..<100 where controller.app?.visibleScreen?.content == nil { await turn() }
      for _ in 0..<10 { await turn() }
      return try XCTUnwrap(controller.app)
    }

    /// Lets the views draw, since no app is running here.
    private func runLoop() { RunLoop.main.run(until: .now + 0.03) }

    private func turn() async {
      runLoop()
      try? await Task.sleep(for: .milliseconds(10))
    }

    private func press(_ id: String, _ app: HyperApp) async throws {
      let screen = try XCTUnwrap(app.visibleScreen)
      await app.perform(try XCTUnwrap(screen.content?.first { $0["id"] == id }), on: screen)
      for _ in 0..<20 { await turn() }
    }

    private let buttons = """
      <button id='ask' label='Question' get='/question' target='#quiz'/>
      <button id='explain' label='Explanation' get='/explanation' target='#quiz'/>
      """

    func testASwapThatAddsOrRemovesTheOnlyListLeavesTheRestAlone() async throws {
      let app = try await open(
        "<player name='a'/><form>\(buttons)<text id='quiz'>Ready</text><player name='b'/></form><player name='c'/>")
      XCTAssertEqual(Set(record.started), ["a", "b", "c"])
      let top = record.offsets["a"]
      try await press("ask", app)
      XCTAssertTrue(try XCTUnwrap(app.visibleScreen?.content).children.contains(where: \.holdsList))
      XCTAssertEqual(record.started.count, 3)
      try await press("explain", app)
      XCTAssertEqual(record.started.count, 3)
      XCTAssertEqual(record.offsets["a"], top)
    }

    func testALongListDrawsOnlyTheRowsInView() async throws {
      let rows = (0..<500).map { "<player name='\($0)'/>" }.joined()
      _ = try await open("<text>Header</text><list>\(rows)</list>")
      XCTAssertGreaterThan(record.started.count, 3)
      XCTAssertLessThan(record.started.count, 100)
    }

    func testTextInARowKeepsAllItsLines() async throws {
      server.on(
        "GET /answer",
        """
        <column id='in' padding='16' spacing='12'><banner tone='success' title='Correct!' message='150 points'/>
        <words name='swapped' text='A question that is long enough to need two lines on a phone'/></column>
        """)
      let long = "text='A question that is long enough to need two lines on a phone'"
      let app = try await open(
        """
        <column spacing='12'>
          <column id='in' padding='16' spacing='12'><button id='go' label='Go' get='/answer' target='#in'/></column>
          <words name='opened' \(long)/>
          <column><words name='one' text='A'/><words name='second' \(long)/></column>
          <column><card><text>Card</text></card><words name='third' \(long)/></column>
        </column>
        <list><item title='Next'/></list>
        """)
      try await press("go", app)
      let line = try XCTUnwrap(record.heights["one"])
      for name in ["opened", "second", "third", "swapped"] {
        XCTAssertGreaterThan(try XCTUnwrap(record.heights[name]), line * 1.5, name)
      }
    }
  }
#endif
