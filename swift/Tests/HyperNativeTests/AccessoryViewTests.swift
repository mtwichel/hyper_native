#if os(macOS)
  import AppKit
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// The real view in a window, for its place and its native state.
  @MainActor final class AccessoryViewTests: XCTestCase {
    private final class Log {
      var made = 0
      var frame = CGRect.zero
      weak var window: NSWindow?
      /// How much of the page can be seen, with nothing over it.
      @MainActor var room: CGFloat {
        guard let view = window?.contentView.flatMap({ scrollView(in: $0) }) else { return 0 }
        return view.frame.height - view.contentInsets.bottom
      }

      @MainActor private func scrollView(in view: NSView) -> NSScrollView? {
        if let found = view as? NSScrollView, found.documentView?.frame.height ?? 0 > 4000 { return found }
        return view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
      }
    }

    /// Has native state of its own.
    private struct Player: View {
      let song: String
      let log: Log
      @State private var isNew = true

      var body: some View {
        Text(song).frame(height: 60)
          .onAppear {
            if isNew { log.made += 1 }
            isNew = false
          }
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.frame = $0 }
      }
    }

    /// Tells how much of the bottom of the screen is taken.
    private struct Page: View {
      var body: some View {
        Color.clear.frame(height: 5000)
      }
    }

    private func expect(line: UInt = #line, _ isDone: () -> Bool) async {
      for _ in 0..<100 where !isDone() {
        turn()
        try? await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertTrue(isDone(), line: line)
    }

    /// Lets the views draw, since no app is running here.
    private func turn() { RunLoop.main.run(until: .now + 0.03) }

    func testItHasItsPlaceAndKeepsItsState() async throws {
      let log = Log()
      let server = FakeServer()
      server.on(
        "GET /",
        #"<app><tab id="a" title="A" href="/a"/><tab id="b" title="B" href="/b"/><accessory id="now"/></app>"#)
      server.on("GET /a", #"<screen title="A"><page/></screen>"#)
      server.on("GET /b", #"<screen title="B"/>"#)
      server.on("GET /next", #"<screen title="Next"/>"#)
      var registry = Registry()
      registry.component("player") { Player(song: $0.string("song") ?? "", log: log) }
      registry.component("page") { _ in Page() }
      NSApplication.shared.setActivationPolicy(.accessory)
      let controller = HyperController()
      let view = HyperView(
        url: URL(string: "https://beside.test/")!, registry: registry, controller: controller, transport: server)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: view)
      // Or it makes the window as small as it can be.
      host.sizingOptions = []
      window.contentView = host
      log.window = window
      window.orderFront(nil)
      defer { window.close() }

      await expect { controller.app?.visibleScreen?.content != nil }
      let app = try XCTUnwrap(controller.app)
      func run(_ xml: String) async throws {
        await app.perform(try Element.parse(Data(xml.utf8)), on: try XCTUnwrap(app.visibleScreen))
      }
      server.on("POST /play", ##"<update target="#now" swap="inner"><player id="p" song="Blue"/></update>"##)
      server.on("POST /stop", ##"<update target="#now" swap="inner"/>"##)
      await expect { log.room > 0 }
      let room = log.room
      try await run(#"<button post="/play"/>"#)
      // At the bottom of the window, beside the sidebar.
      await expect { log.frame.height == 60 && log.frame.maxY == window.frame.height }
      await expect { log.room == room - 60 }
      try await run(#"<button post="/stop"/>"#)
      await expect { log.room == room }
      try await run(#"<button post="/play"/>"#)
      await expect { log.room == room - 60 }
      log.made = 0

      try await run(#"<button get="/next" open="push"/>"#)
      XCTAssertEqual(app.visibleScreen?.title, "Next")
      await app.select(tab: "b").value
      await expect { app.visibleScreen?.title == "B" && log.frame.maxY == window.frame.height }
      XCTAssertEqual(log.made, 0)
      XCTAssertEqual(log.frame.height, 60)
    }
  }
#endif
