#if os(macOS)
  import AppKit
  import SwiftUI
  import XCTest
  @testable import HyperNative

  /// What VoiceOver finds in the real views. With XCTest for the reason in MacSheetTests.
  @MainActor final class ControlViewTests: XCTestCase {
    let server = FakeServer()
    private var window: NSWindow!

    override func tearDown() async throws { window?.close() }

    /// Shows a screen with this content.
    func show(_ content: String, registry: Registry = Registry()) async throws -> HyperApp {
      server.on("GET /", #"<app href="/home"/>"#)
      server.on("GET /home", "<screen title=\"Home\">\(content)</screen>")
      NSApplication.shared.setActivationPolicy(.accessory)
      let controller = HyperController()
      let view = HyperView(url: URL(string: "https://views.test/")!, registry: registry, controller: controller, transport: server)
      window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 500, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: view)
      host.sizingOptions = []
      window.contentView = host
      window.orderFront(nil)
      // SwiftUI describes its views only to a screen reader.
      NSApplication.shared.accessibilitySetValue(true as NSNumber, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
      for _ in 0..<100 where controller.app?.visibleScreen?.content == nil { try await turn() }
      for _ in 0..<5 { try await turn() }
      return try XCTUnwrap(controller.app)
    }

    /// Lets the views draw, since no app is running here.
    private func draw() { RunLoop.main.run(until: .now + 0.03) }
    func turn() async throws {
      draw()
      try await Task.sleep(for: .milliseconds(20))
    }

    /// Something on the page that a screen reader can reach. SwiftUI's own kind answers only to the names of AppKit's methods.
    struct Reachable {
      let object: NSObject
      func ask<Value>(_ name: String) -> Value? {
        object.responds(to: Selector((name))) ? object.value(forKey: name) as? Value : nil
      }
      var label: String? { ask("accessibilityLabel") ?? (ask("accessibilityTitle") as NSAttributedString?)?.string }
      var isEnabled: Bool { ask("isAccessibilityEnabled") ?? true }
      var isSelected: Bool { ask("isAccessibilitySelected") ?? false }
      func press() { _ = object.perform(Selector(("accessibilityPerformPress"))) }
      @MainActor var children: [Reachable] {
        // AppKit fills the rows of a table for a screen reader only.
        if let table = object as? NSTableView {
          return (0..<table.numberOfRows).compactMap { table.rowView(atRow: $0, makeIfNecessary: true) }
            .flatMap { $0.subviews }.map(Reachable.init)
        }
        let children: [NSObject] = ask("accessibilityChildren") ?? []
        return (children.isEmpty ? (object as? NSView)?.subviews ?? [] : children).map(Reachable.init)
      }
      @MainActor var all: [Reachable] { [self] + children.flatMap { $0.all } }
    }
    func reachable() -> [Reachable] { Reachable(object: window.contentView!).all }
    func reachable(_ label: String) throws -> Reachable { try XCTUnwrap(reachable().first { $0.label == label }, label) }

    func testWhateverIsDisabledSaysSo() async throws {
      var registry = Registry(catalog: "test/1")
      registry.component("person") { Text($0.isDisabled ? "Zoe" : "Nobody") }
      registry.input("stars") { node in Button("Five") { node.value.wrappedValue = "5" } }
      _ = try await show(
        """
        <column><card post="/do" disabled="true"><text>Card</text></card><person post="/do" disabled="true"/>
        <card post="/do" disabled="true"><text>Outer</text><button label="Inside" post="/do"/></card>
        <chip post="/do" disabled="true">Chip</chip><chip post="/do">Free</chip><toggle name="t" label="Toggle" disabled="true"/>
        <text-field name="f" label="Field" disabled="true"/><stars name="d" disabled="true"/></column>
        """, registry: registry)
      for label in ["Card", "Zoe", "Outer", "Chip", "Toggle", "Field", "Five"] {
        XCTAssertFalse(try reachable(label).isEnabled, label)
      }
      for label in ["Inside", "Free"] { XCTAssertTrue(try reachable(label).isEnabled, label) }
    }

    func testWhateverIsSelectedSaysSo() async throws {
      let app = try await show(
        """
        <column><chip id="a" selected="true" icon="home" put="/x">A</chip><chip id="b" selected="false" put="/x">B</chip>
        <card id="c" selected="true" put="/x"><text>C</text></card><item id="d" title="D" selected="true" put="/x"/>
        <card id="e" selected="true" put="/x"><text>E</text><button label="Inside" put="/x"/></card>
        <chip selected="true">F</chip><button id="flip" label="Flip" post="/flip"/></column>
        """)
      func selected() throws -> [Bool] { try ["A", "B", "C", "D", "E", "Inside"].map { try reachable($0).isSelected } }
      XCTAssertEqual(try selected(), [true, false, true, true, true, false])
      XCTAssertNoThrow(try reachable("Selected"))
      server.on(
        "POST /flip",
        """
        <response><update target="#a" selected="false"/><update target="#b" selected="true"/><update target="#c" selected="false"/>
        <update target="#d" selected="false"/><update target="#e" selected="false"/></response>
        """)
      let screen = try XCTUnwrap(app.visibleScreen)
      await app.tap(try XCTUnwrap(screen.content?.first { $0.id == "flip" }), on: screen)
      for _ in 0..<5 { try await turn() }
      XCTAssertEqual(try selected(), [false, true, false, false, false, false])
    }

    func testChipsAndCardsSaySoWhatIsChosen() async throws {
      let app = try await show(
        """
        <form id="f" post="/do"><picker name="milk" style="chips"><option value="no" label="None" disabled="true"/><option value="oat" label="Oat"/>
        <option value="soy" label="Soy"/></picker><multi-picker id="m" name="extra" style="cards" max="2" value="gone"><option value="a" label="A" detail="+1" icon="add"/>
        <option value="b" label="B"/><option value="c" label="C"/><option value="gone" label="Gone" disabled="true"/></multi-picker>
        <button id="go" submit="true"/></form>
        """)
      let labels = ["None", "Oat", "Soy", "A, +1", "B", "C", "Gone"]
      func each<Value>(_ value: (Reachable) -> Value) throws -> [Value] { try labels.map { try value(reachable($0)) } }
      XCTAssertEqual(try each(\.isSelected), [false, true, false, false, false, false, true])
      XCTAssertEqual(try each(\.isEnabled), [false, true, true, true, true, true, false])
      for label in ["Soy", "None", "A, +1"] { try reachable(label).press() }
      for _ in 0..<5 { try await turn() }
      XCTAssertEqual(try each(\.isSelected), [false, false, true, true, false, false, true])
      XCTAssertEqual(try each(\.isEnabled), [false, true, true, true, false, false, false])
      let screen = try XCTUnwrap(app.visibleScreen)
      server.on("POST /do", "", status: 204)
      await app.tap(try XCTUnwrap(screen.content?.first { $0.id == "go" }), on: screen)
      XCTAssertEqual(server.requests.last, "POST /do milk=soy&extra=gone&extra=a")
    }

    func testTheOtherStylesShowWhatTheyCanOfAnOption() async throws {
      let extras = #"<option value="s" label="Small" detail="8 oz" icon="bag"/><option value="m" label="Medium" disabled="true"/>"#
      _ = try await show(
        """
        <column><picker name="b" label="B" style="segmented">\(extras)</picker><picker name="c" label="C" style="inline">\(extras)</picker>
        <picker name="a" label="Menu">\(extras)</picker></column>
        """)
      let options = reachable().filter { $0.label?.hasPrefix("Small") == true || $0.label?.hasPrefix("Medium") == true }
      XCTAssertEqual(options.map(\.label), ["Small, 8 oz", "Medium", "Small, 8 oz", "Medium"])
      XCTAssertEqual(options.map(\.isEnabled), [true, false, true, false])
      XCTAssertNoThrow(try reachable("Menu"))
    }
  }
#endif
