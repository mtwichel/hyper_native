#if os(macOS)
  import AppKit
  import MapKit
  import SwiftUI
  import XCTest
  @testable import HyperNative
  @testable import HyperNativeMap

  /// What a map shows, and what a pin does. MapTest.kt, map_test.dart and map.test.ts have the same.
  @MainActor final class MapTests: XCTestCase {
    private final class Server: Transport, @unchecked Sendable {
      var answers: [String: String] = [:]
      var requests: [String] = []

      func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = "\(request.httpMethod ?? "GET") \(request.url!.path)"
        requests.append(key)
        let xml = answers[key]
        let response = HTTPURLResponse(
          url: request.url!, statusCode: xml == nil ? 404 : 200, httpVersion: nil,
          headerFields: ["Content-Type": "application/vnd.hyper+xml"])!
        return (Data((xml ?? "").utf8), response)
      }
    }

    private final class Storage: CacheStorage, @unchecked Sendable {
      func read(_ file: String) async -> Data? { nil }
      func write(_ file: String, _ data: Data) {}
      func delete(_ files: [String]) {}
      func keepOnly(_ files: Set<String>) {}
    }

    private let server = Server()

    private func node(_ xml: String, words: Words = Words()) throws -> Node {
      var registry = Registry()
      registry.words = words
      let cache = ScreenCache(storage: Storage())
      let app = HyperApp(
        home: URL(string: "http://shop.test/")!, transport: server, inputs: registry.inputs, catalogs: registry.catalogs,
        cache: cache, openExternally: { _ in true })
      return Node(
        element: try Element.parse(Data(xml.utf8)), screen: Screen(url: URL(string: "http://shop.test/shops")!), app: app,
        registry: registry)
    }

    func testReadsThePins() throws {
      let pins = Pin.all(in: try node("""
        <map>
          <pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" selected="true" get="/shops/soho"/>
          <slot id="more"><pin id="soho" latitude="51.5" longitude="-0.1" title="Bank"/></slot>
          <pin latitude="91" longitude="0" title="Nowhere"/>
          <pin title="Nowhere"/>
          <fallback><pin latitude="1" longitude="1" title="Old"/></fallback>
        </map>
        """))
      XCTAssertEqual(pins.map(\.title), ["Soho", "Bank"])
      XCTAssertEqual(pins.map(\.isSelected), [true, false])
      XCTAssertEqual(pins.map(\.node.isTappable), [true, false])
      XCTAssertEqual(Set(pins.map(\.id)).count, 2)
    }

    func testAPinWithoutATitleHasTheAppsWord() throws {
      let map = #"<map><pin latitude="1" longitude="1"/></map>"#
      XCTAssertEqual(Pin.all(in: try node(map)).map(\.title), ["Pin"])
      XCTAssertEqual(Pin.all(in: try node(map, words: Words { $0.pin = "Nadel" })).map(\.title), ["Nadel"])
    }

    func testAllPinsFit() throws {
      func place(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
      }
      XCTAssertNil(area(around: []))
      let places = [place(51.51, -0.13), place(51.45, -0.2), place(51.6, 0.1)]
      let all = try XCTUnwrap(area(around: places))
      for each in places { XCTAssertTrue(all.insetBy(dx: all.width / 6, dy: all.height / 6).contains(MKMapPoint(each))) }
      let one = try XCTUnwrap(area(around: [place(51.51, -0.13)]))
      XCTAssertEqual(one.width * MKMetersPerMapPointAtLatitude(51.51), 1000, accuracy: 1)
    }

    func testAPinRunsItsControlAndAnUpdateKeepsTheCamera() async throws {
      // Nothing is drawn then, so there would be nothing to find.
      let session = CGSessionCopyCurrentDictionary() as? [String: Any]
      try XCTSkipIf(session?["CGSSessionScreenIsLocked"] as? Bool == true, "The Mac is locked")
      server.answers = [
        "GET /": #"<app href="/shops"/>"#,
        "GET /shops": """
          <screen title="Shops"><map id="shops" label="Shops near you">
            <pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" get="/soho" target="#none"/>
            <pin latitude="51.45" longitude="-0.2" title="Putney"/>
          </map></screen>
          """,
        "GET /soho": ##"""
          <response>
            <update target="#soho" selected="true"/>
            <update target="#shops" swap="append"><pin latitude="40.7" longitude="-74" title="New York"/></update>
          </response>
          """##,
      ]
      var registry = Registry()
      registry.addMap()
      let view = NSHostingView(
        rootView: HyperView(url: URL(string: "https://map.test/")!, registry: registry, transport: server))
      // Or it makes the window as small as it can be.
      view.sizingOptions = []
      NSApplication.shared.setActivationPolicy(.accessory)
      // As a screen reader does, without which SwiftUI tells nothing about its views.
      NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: true, with: "AXEnhancedUserInterface")
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = view
      window.orderFront(nil)
      defer { window.close() }

      await wait { self.spoken("Soho", in: view) != nil && self.map(in: view)?.annotations.count == 2 }
      let map = try XCTUnwrap(map(in: view))
      let camera = map.visibleMapRect
      for annotation in map.annotations { XCTAssertTrue(camera.contains(MKMapPoint(annotation.coordinate))) }

      XCTAssertNotNil(spoken("Shops near you", in: view))
      XCTAssertNotNil(spoken("Putney", in: view))
      let pin = try XCTUnwrap(spoken("Soho", in: view))
      XCTAssertEqual(pin.accessibilityRole?(), .button)
      XCTAssertEqual(pin.accessibilityPerformPress?(), true)
      await wait { map.annotations.count == 3 }
      XCTAssertEqual(server.requests.last, "GET /soho")
      await wait { self.spoken("Soho", in: view)?.isAccessibilitySelected?() == true }
      XCTAssertEqual(map.visibleMapRect.midX, camera.midX, accuracy: 1)
      XCTAssertEqual(map.visibleMapRect.width, camera.width, accuracy: 1)
    }

    private func map(in view: NSView?) -> MKMapView? {
      view as? MKMapView ?? view?.subviews.lazy.compactMap(map).first
    }

    /// What a screen reader finds under a name.
    private func spoken(_ name: String, in parent: AnyObject) -> AnyObject? {
      if !(parent is NSView), parent.accessibilityLabel?() == name { return parent }
      var children = (parent.accessibilityChildren?() ?? nil) ?? []
      // AppKit fills the rows of a table for a screen reader only.
      if let table = parent as? NSTableView {
        children = (0..<table.numberOfRows).flatMap { row -> [NSView] in
          table.rowView(atRow: row, makeIfNecessary: true)?.subviews ?? []
        }
      } else if children.isEmpty, let view = parent as? NSView {
        children = view.subviews
      }
      return children.lazy.compactMap { self.spoken(name, in: $0 as AnyObject) }.first
    }

    private func wait(line: UInt = #line, _ isDone: () -> Bool) async {
      for _ in 0..<150 where !isDone() {
        draw()
        try? await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertTrue(isDone(), line: line)
    }

    /// Lets the views draw, since no app is running here.
    private func draw() { RunLoop.main.run(until: .now + 0.03) }
  }
#endif
