#if os(iOS) || os(macOS)
  import SwiftUI
  import Testing
  @testable import HyperNative

  /// The web client's icons.test.ts compares the names with those of the others.
  @MainActor struct IconTests {
    /// Not on the main actor, which other tests need meanwhile.
    @Test nonisolated func everyBuiltInIconIsASymbol() {
      for (name, symbol) in coreIcons {
        #if os(iOS)
          #expect(UIImage(systemName: symbol) != nil, "\(name)")
        #else
          #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(name)")
        #endif
      }
    }

    @Test func anIconOfTheAppWins() {
      var registry = Registry()
      registry.icon("play", systemName: "sailboat")
      #expect(registry.icons["play"] == "sailboat")
    }
  }
#endif
