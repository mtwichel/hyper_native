#if os(iOS) || os(macOS)
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// The platform's own field, as the user meets it. With XCTest for the reason in MacSheetTests.
  @MainActor final class PhoneFieldTests: XCTestCase {
    private let server = FakeServer()
    private let controller = HyperController()

    private func find<V>(_ type: V.Type, in view: PlatformView) -> V? {
      view as? V ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func wait<V>(for find: () -> V?) async throws -> V {
      for _ in 0..<100 {
        turn(0.03)
        if let found = find() { return found }
        try await Task.sleep(for: .milliseconds(20))
      }
      return try XCTUnwrap(find())
    }

    /// Lets the views draw, since no app is running here.
    private func turn(_ seconds: Double) { RunLoop.main.run(until: .now + seconds) }

    private var view: some View {
      server.on("GET /", #"<app href="/form"/>"#)
      server.on("GET /form", #"<screen title="Form"><form><text-field name="p" kind="phone" country="US"/></form></screen>"#)
      return HyperView(
        url: URL(string: "https://phone.test/")!, registry: Registry(), controller: controller, transport: server)
    }

    private var sent: String? {
      guard let app = controller.app, let screen = app.visibleScreen, let field = screen.content?.first(where: { $0.isPhone })
      else { return nil }
      return app.value(of: field, on: screen)
    }

    func testTypingFastAndEditingInTheMiddle() async throws {
      #if targetEnvironment(macCatalyst)
        throw XCTSkip("Catalyst has no windows without an app.")
      #endif
      #if os(macOS)
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFront(nil)
        defer { window.close() }
        let field = try await wait { find(NSTextField.self, in: window.contentView!).flatMap { $0.isEditable ? $0 : nil } }
        window.makeFirstResponder(field)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        func text() -> String { editor.string }
        func cursor() -> Int { editor.selectedRange().location }
        func move(_ cursor: Int) { editor.setSelectedRange(NSRange(location: cursor, length: 0)) }
        func type(_ text: String) { editor.insertText(text, replacementRange: editor.selectedRange()) }
        func delete() { editor.doCommand(by: #selector(NSResponder.deleteBackward)) }
      #else
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        let field = try await wait { find(UITextField.self, in: window) }
        XCTAssertEqual(field.keyboardType, .phonePad)
        XCTAssertEqual(field.textContentType, .telephoneNumber)
        field.becomeFirstResponder()
        func text() -> String { field.text ?? "" }
        func cursor() -> Int { field.offset(from: field.beginningOfDocument, to: field.selectedTextRange!.start) }
        func move(_ cursor: Int) {
          let place = field.position(from: field.beginningOfDocument, offset: cursor)!
          field.selectedTextRange = field.textRange(from: place, to: place)
        }
        /// UIKit sends this through the app, and none is running here.
        func tell() { for target in field.allTargets { (target as? NSObject)?.perform(Selector(("changed:")), with: field) } }
        func type(_ text: String) {
          field.insertText(text)
          tell()
        }
        func delete() {
          field.deleteBackward()
          tell()
        }
      #endif
      // Without a turn of the run loop between them.
      for key in "2125550123" { type(String(key)) }
      XCTAssertEqual(text(), "(212) 555-0123")
      XCTAssertEqual(sent, "+12125550123")
      move(7)
      type("9")
      XCTAssertEqual(text(), "(212) 595-50123")
      XCTAssertEqual(cursor(), 8)
      delete()
      XCTAssertEqual(text(), "(212) 555-0123")
      XCTAssertEqual(cursor(), 7)
      turn(0.1)
      XCTAssertEqual(text(), "(212) 555-0123")
      XCTAssertEqual(sent, "+12125550123")
    }
  }

  #if os(macOS)
    private typealias PlatformView = NSView
  #else
    private typealias PlatformView = UIView
  #endif
#endif
