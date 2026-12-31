#if os(macOS)
  import AppKit
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// SwiftUI on the Mac can refuse to open a sheet without a word, so this looks for the real one.
  /// With XCTest, since opening a window holds up the main thread, and the other tests measure time there.
  @MainActor final class MacSheetTests: XCTestCase {
    private func expect(line: UInt = #line, _ isDone: () -> Bool) async {
      for _ in 0..<100 where !isDone() {
        turn()
        try? await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertTrue(isDone(), line: line)
    }

    /// Lets the views draw, since no app is running here.
    private func turn() { RunLoop.main.run(until: .now + 0.03) }

    func testAPushedScreenCanOpenASheet() async throws {
      let server = FakeServer()
      server.on("GET /", #"<app><tab id="a" title="A" href="/a"/><tab id="b" title="B" href="/b"/></app>"#)
      server.on("GET /a", #"<screen title="A"><list><item id="next" title="Next" get="/next"/></list></screen>"#)
      server.on("GET /next", #"<screen title="Next"><button id="open" label="Open" get="/sheet" open="sheet"/></screen>"#)
      server.on("GET /sheet", #"<screen title="Sheet"><list><item title="Row"/></list></screen>"#)
      NSApplication.shared.setActivationPolicy(.accessory)
      let controller = HyperController()
      let view = HyperView(
        url: URL(string: "https://mac.test/")!, registry: Registry(), controller: controller, transport: server)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = NSHostingView(rootView: view)
      window.orderFront(nil)
      defer { window.close() }

      await expect { controller.app?.visibleScreen?.content != nil }
      let app = try XCTUnwrap(controller.app)
      func press(_ id: String) async throws {
        let screen = try XCTUnwrap(app.visibleScreen)
        let control = try XCTUnwrap(screen.content?.first { $0["id"] == id })
        await app.perform(control, on: screen)
      }
      try await press("next")
      XCTAssertEqual(app.visibleScreen?.title, "Next")
      try await press("open")
      await expect { window.attachedSheet != nil }
      let sheet = try XCTUnwrap(window.attachedSheet)
      XCTAssertGreaterThan(sheet.frame.height, 300)

      app.closeSheet(with: try XCTUnwrap(app.visibleScreen))
      await expect { window.attachedSheet == nil }
    }
  }
#endif
