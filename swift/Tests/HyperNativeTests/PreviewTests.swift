#if os(iOS) || os(macOS)
  import SwiftUI
  import Testing
  @testable import HyperNative

  // From here on as in an app, which docs/own-components.md shows.

  private struct DrinkCard: View {
    let name: String
    let price: String

    var body: some View {
      HStack {
        Text(name)
        Spacer()
        Text(price)
      }
      .padding()
      .frame(width: 280)
      .background(.tint)
    }
  }

  extension Registry {
    @MainActor fileprivate static var coffee: Registry {
      var registry = Registry(catalog: "coffee/1")
      registry.component("drink-card") { DrinkCard(name: $0.string("name") ?? "", price: $0.string("price") ?? "") }
      registry.input("star-rating", default: { _ in "0" }) { node in
        Stepper(node.value.wrappedValue, value: Binding { Int(node.value.wrappedValue) ?? 0 } set: { node.value.wrappedValue = "\($0)" })
      }
      return registry
    }
  }

  #Preview {
    HyperPreview(#"<drink-card name="Latte" price="$4.50"/>"#, registry: .coffee, theme: Theme(accent: .orange))
  }

  /// PreviewTest.kt, preview_test.dart and preview.test.ts have the same.
  @MainActor struct PreviewTests {
    private let sent = SentRequests()

    /// The color in the middle of the left edge, and how large the picture is.
    private func picture(of markup: String, theme: Theme = Theme()) throws -> (data: Data, width: Int, height: Int) {
      let renderer = ImageRenderer(content: HyperPreview(markup, registry: .coffee, theme: theme))
      let image = try #require(renderer.cgImage)
      return (try #require(image.dataProvider?.data) as Data, image.width, image.height)
    }

    @Test func aPictureChangesWithTheMarkupAndTheTheme() throws {
      let latte = try picture(of: #"<drink-card name="Latte" price="$4.50"/>"#, theme: Theme(accent: .orange))
      #expect(latte.width == 280)
      #expect(latte.height > 20)
      #expect(try picture(of: #"<drink-card name="Latte" price="$4.50"/>"#, theme: Theme(accent: .orange)).data == latte.data)
      #expect(try picture(of: #"<drink-card name="Mocha" price="$4.50"/>"#, theme: Theme(accent: .orange)).data != latte.data)
      #expect(try picture(of: #"<drink-card name="Latte" price="$4.50"/>"#, theme: Theme(accent: .blue)).data != latte.data)
    }

    @Test func aTapSaysWhatWouldHaveBeenSent() async throws {
      let preview = HyperPreview(
        """
        <drink-card id="latte" name="Latte" get="/menu/latte?size=large" open="push"/>
        <drink-card id="remove" name="Mocha" delete="/bag/7" confirm="Remove it?"/>
        <form post="/reviews" id="review"><star-rating name="stars" value="4"/><text-field name="words"/></form>
        <button id="send" label="Send" submit="review"/>
        """, registry: .coffee, sent: sent)
      try await preview.tap("latte")
      try await preview.tap("remove")
      try await preview.enter("5", into: "stars")
      try await preview.enter("Very good", into: "words")
      try await preview.tap("send")
      // No screen opened, so everything is still there.
      try await preview.tap("latte")
      #expect(sent.requests == [
        "GET /menu/latte?size=large", "DELETE /bag/7", "POST /reviews stars=5&words=Very%20good", "GET /menu/latte?size=large",
      ])
    }

    @Test func anInputThatSavesItself() async throws {
      let preview = HyperPreview(#"<star-rating name="stars" put="/stars"/>"#, registry: .coffee, sent: sent)
      try await preview.enter("3", into: "stars")
      #expect(sent.requests == ["PUT /stars stars=3"])
    }

    @Test func whatIsWrongIsSaid() async throws {
      await #expect(throws: HyperPreview.NotFound.self) { try await HyperPreview("<text>", registry: .coffee).tap("latte") }
      await #expect(throws: HyperPreview.NotFound.self) { try await HyperPreview("<text/>", registry: .coffee).tap("latte") }
      #expect(try picture(of: "<text>").width > 0)
    }

    @Test func aWholeScreen() async throws {
      let preview = HyperPreview(
        #"<screen title="Menu"><list><item id="latte" title="Latte" get="/menu/latte"/></list></screen>"#, registry: .coffee, sent: sent)
      try await preview.tap("latte")
      #expect(sent.requests == ["GET /menu/latte"])
    }
  }
#endif
