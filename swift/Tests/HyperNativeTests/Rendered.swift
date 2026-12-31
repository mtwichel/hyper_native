#if os(iOS) || os(macOS)
  import SwiftUI
  @testable import HyperNative

  /// Draws markup as an app does, on a page of its own.
  @MainActor func rendered(
    _ xml: String, registry: Registry = Registry(), width: CGFloat = 320, scale: CGFloat = 2, scheme: ColorScheme = .light
  ) throws -> CGImage? {
    let element = try Element.parse(Data(xml.utf8))
    let url = URL(string: "http://shop.test/")!
    let app = HyperApp(
      home: url, transport: FakeServer(), inputs: [:], catalogs: [], cache: ScreenCache(storage: MemoryStorage()),
      openExternally: { _ in true })
    let view = ElementView(element: element, screen: Screen(url: url))
      .environment(app)
      .environment(\.registry, registry)
      .frame(width: width)
      .background(scheme == .dark ? Color.black : .white)
      .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return renderer.cgImage
  }
#endif
