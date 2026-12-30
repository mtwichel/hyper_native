// The views are iOS only, so these need a simulator or Mac Catalyst.
#if os(iOS)
  import SwiftUI
  import Testing
  @testable import HyperNative

  /// What a component can do. NodeTest.kt, node_test.dart and node.test.ts have the same.
  @MainActor struct NodeTests {
    let server = FakeServer()

    private func node(_ tag: String = "photo", _ attributes: [String: String] = [:]) -> Node {
      var registry = Registry()
      registry.icon("cup", systemName: "cup.and.saucer")
      let app = HyperApp(home: URL(string: "http://shop.test/")!, transport: server, inputs: ["find": { _ in "" }],
        catalogs: ["core/1"], cache: ScreenCache(storage: MemoryStorage()), openExternally: { _ in true })
      return Node(
        element: Element(tag: tag, attributes: attributes, children: [], text: "", uid: 0),
        screen: Screen(url: URL(string: "http://shop.test/menu/latte")!), app: app,
        registry: registry)
    }

    @Test func anAddressStartsFromItsScreen() {
      func url(_ text: String) -> String? { node("photo", ["src": text]).url("src")?.absoluteString }
      #expect(url("a.png") == "http://shop.test/menu/a.png")
      #expect(url("/a.png?b=1") == "http://shop.test/a.png?b=1")
      #expect(url("https://cdn.test/a.png") == "https://cdn.test/a.png")
      #expect(url("javascript:alert(1)") == nil)
      #expect(url("file:///etc/hosts") == nil)
      #expect(url("http://[") == nil)
      #expect(node().url("src") == nil)
    }

    @Test func iconsComeFromTheRegistry() {
      let node = node("photo", ["icon": "cup", "other": "nope"])
      #expect(node.icon("icon") == Image(systemName: "cup.and.saucer"))
      #expect(node.iconNamed("cup") == Image(systemName: "cup.and.saucer"))
      #expect(node.icon("other") == Image(systemName: "questionmark.square.dashed"))
      #expect(node.icon("missing") == nil)
    }

    @Test func anInputCanWaitWhileTheUserTypes() async throws {
      let text = node("find", ["name": "q", "get": "/results", "target": "#none"]).value(delay: Node.typingDelay)
      text.wrappedValue = "l"
      text.wrappedValue = "la"
      try await Task.sleep(for: .milliseconds(100))
      #expect(server.requests.isEmpty)
      try await Task.sleep(for: .milliseconds(500))
      #expect(server.requests == ["GET /results?q=la"])
    }
  }
#endif
