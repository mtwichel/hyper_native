#if os(macOS)
  import AppKit
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// Which views SwiftUI really makes, in a window. With XCTest, as MacSheetTests.
  @MainActor final class LayoutViewTests: XCTestCase {
    private final class Log {
      var drawn: Set<String> = []
      var frames: [String: CGRect] = [:]
    }

    private var window: NSWindow?
    private var controller = HyperController()
    private var log = Log()
    private let server = FakeServer()

    private var screen: Screen { get throws { try XCTUnwrap(controller.app?.visibleScreen) } }

    private func open(_ content: String, width: CGFloat = 600, hasOwnGrid: Bool = false) async throws {
      server.on("GET /", #"<app href="/home"/>"#)
      server.on("GET /home", "<screen title='Home'>\(content)</screen>")
      var registry = Registry(catalog: "test/1")
      let log = log
      registry.component("probe") { node in
        let name = node.string("name") ?? ""
        let _ = log.drawn.insert(name)
        let width = node.double("width").map { CGFloat($0) }
        Text(name).frame(width: width, height: node.double("height") ?? 50)
          .frame(maxWidth: width == nil ? .infinity : nil)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.frames[name] = $0 }
      }
      if hasOwnGrid {
        registry.component("grid") { node in
          let _ = log.drawn.insert("own \(node.string("n") ?? "")")
          Text("Own").onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.frames["own"] = $0 }
        }
      }
      NSApplication.shared.setActivationPolicy(.accessory)
      let view = HyperView(
        url: URL(string: "https://mac.test/")!, registry: registry, controller: controller, transport: server)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      // Otherwise the window gets as small as its content.
      window.contentView = NSHostingView(rootView: view.frame(width: width, height: 500))
      window.orderFront(nil)
      self.window = window
      await expect { self.controller.app?.visibleScreen?.content != nil && !log.frames.isEmpty }
      await settle()
    }

    override func tearDown() async throws { window?.close() }

    private func expect(line: UInt = #line, _ isDone: () -> Bool) async {
      for _ in 0..<100 where !isDone() {
        turn(0.03)
        try? await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertTrue(isDone(), line: line)
    }

    /// Lets the views draw, since no app is running here.
    private func turn(_ seconds: TimeInterval) { RunLoop.main.run(until: .now + seconds) }

    private func settle() async {
      for _ in 0..<10 {
        turn(0.02)
        try? await Task.sleep(for: .milliseconds(5))
      }
    }

    private func probes(_ range: Range<Int>, _ attributes: String = "") -> String {
      range.map { "<probe name='\($0)' \(attributes)/>" }.joined()
    }

    // MARK: Carousel

    func testALongCarouselDrawsOnlyWhatIsInView() async throws {
      for (before, after) in [("", ""), ("<list><item title='A'/></list>", "<list><item title='B'/></list>"), ("<card>", "</card>")] {
        log.drawn = []
        try await open("\(before)<carousel>\(probes(0..<1000, "width='100'"))</carousel>\(after)")
        XCTAssertTrue(log.drawn.contains("3"))
        XCTAssertLessThan(log.drawn.count, 40)
        window?.close()
        controller = HyperController()
      }
    }

    func testACarouselIsAsHighAsItsHighestCard() async throws {
      try await open("<carousel><probe name='a' width='80'/><probe name='b' width='80' height='120'/></carousel><probe name='below'/>")
      let frames = log.frames
      let (a, b, below) = (try XCTUnwrap(frames["a"]), try XCTUnwrap(frames["b"]), try XCTUnwrap(frames["below"]))
      XCTAssertEqual(a.minY, b.minY, accuracy: 1)
      XCTAssertGreaterThanOrEqual(below.minY, b.maxY)
    }

    func testACardIsAsWideAsItNeedsToBeOrAsTheServerSays() async throws {
      try await open("<carousel><probe name='wide'/><probe name='own' width='60'/></carousel><carousel item-width='120'><probe name='set'/></carousel>")
      XCTAssertEqual(try XCTUnwrap(log.frames["wide"]).width, 280, accuracy: 1)
      XCTAssertEqual(try XCTUnwrap(log.frames["own"]).width, 60, accuracy: 1)
      XCTAssertEqual(try XCTUnwrap(log.frames["set"]).width, 120, accuracy: 1)
    }

    // MARK: Grid

    /// How many probes are in each line from the top, by where they are.
    private func lines() -> [Int] {
      let shown = log.frames.filter { Int($0.key) != nil }
      return Dictionary(grouping: shown.values) { Int($0.minY.rounded()) }.sorted { $0.key < $1.key }.map(\.value.count)
    }

    func testAGridBetweenOtherThingsMakesOnlyTheLinesInView() async throws {
      try await open("<text>Header</text><grid>\(probes(0..<1000))</grid><list><item title='A'/></list>")
      XCTAssertEqual(lines().first, 3)
      XCTAssertTrue(log.drawn.contains("8"))
      XCTAssertLessThan(log.drawn.count, 100)
      let widths = ["0", "1", "2"].compactMap { log.frames[$0]?.width }
      XCTAssertEqual(widths.count, 3)
      XCTAssertEqual(widths[0], widths[2], accuracy: 1)
    }

    func testTheColumnsOfAGridFollowItsWidth() async throws {
      for (width, columns) in [(CGFloat(320), 1), (420, 2), (900, 5)] {
        log.frames = [:]
        try await open("<grid>\(probes(0..<7))</grid>", width: width)
        XCTAssertEqual(lines().first, columns, "\(width)")
        XCTAssertEqual(lines().reduce(0, +), 7)
        window?.close()
        controller = HyperController()
      }
    }

    func testAGridInAColumnHasColumnsToo() async throws {
      try await open("<column><grid>\(probes(0..<4))</grid><probe name='below'/></column>")
      XCTAssertEqual(lines(), [3, 1])
      XCTAssertGreaterThan(try XCTUnwrap(log.frames["below"]).minY, try XCTUnwrap(log.frames["3"]).minY)
    }

    func testTheLastCardOfAGridLoadsMore() async throws {
      let last = "<probe name='last' get='/more' trigger='appear' target='#g' swap='append'/>"
      server.on("GET /more", "<response>\(probes(5..<9))</response>")
      try await open("<grid id='g'>\(probes(0..<4))\(last)</grid>")
      await expect { self.log.drawn.contains("8") }
      XCTAssertEqual(server.requests.filter { $0 == "GET /more" }.count, 1)
      // Only once it is in view.
      controller = HyperController()
      try await open("<grid id='g'>\(probes(10..<400))\(last)</grid>")
      XCTAssertEqual(server.requests.filter { $0 == "GET /more" }.count, 1)
    }

    func testAnAppsOwnGridTakesItsPlaceEverywhere() async throws {
      try await open(
        "<grid n='1'>\(probes(0..<3))</grid><form><grid n='2'/><list><item title='A'/></list></form><slot id='s'><grid n='3'/></slot>",
        hasOwnGrid: true)
      XCTAssertEqual(log.drawn, ["own 1", "own 2", "own 3"])
      window?.close()
      controller = HyperController()
      log.drawn = []
      log.frames = [:]
      try await open("<grid n='4'>\(probes(0..<3))</grid>", hasOwnGrid: true)
      XCTAssertEqual(log.drawn, ["own 4"])
    }

    // MARK: Collapsible sections

    private func click(at point: CGPoint) async throws {
      let window = try XCTUnwrap(window)
      let height = window.frame.height
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        window.sendEvent(try XCTUnwrap(event))
        turn(0.05)
      }
      await settle()
    }

    func testATapOnItsHeaderOpensASection() async throws {
      let section = "<section collapsible='true' header='More'><probe name='row'/></section>"
      for (before, after) in [("<list><section><probe name='top'/></section>", "</list>"), ("<probe name='top'/><list>", "</list>"), ("<column><probe name='top'/>", "</column>")] {
        try await open(before + section + after)
        XCTAssertFalse(log.drawn.contains("row"), before)
        let requests = server.requests
        let top = try XCTUnwrap(log.frames["top"])
        // The header is somewhere below what is above it.
        for y in stride(from: top.maxY + 6, to: top.maxY + 80, by: 12) where !log.drawn.contains("row") {
          try await click(at: CGPoint(x: top.minX + 24, y: y))
        }
        XCTAssertTrue(log.drawn.contains("row"), before)
        XCTAssertEqual(server.requests, requests)
        window?.close()
        controller = HyperController()
        log.drawn = []
      }
    }

    func testAnErrorOpensASection() async throws {
      try await open("<list><section collapsible='true' header='A'><probe name='a'/></section><section collapsible='true' header='B'><probe name='b' error='No'/></section></list>")
      XCTAssertEqual(log.drawn, ["b"])
    }
  }
#endif
