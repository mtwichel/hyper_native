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

    private func open(_ content: String, width: CGFloat = 600) async throws {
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
  }
#endif
