import HyperNative
import SwiftUI

@main
struct CoffeeApp: App {
  /// The SERVER_URL build setting, which run.sh can change.
  private let server = Bundle.main.object(forInfoDictionaryKey: "ServerURL") as! String
  private let hyper = HyperController()

  var body: some Scene {
    WindowGroup {
      HyperView(url: URL(string: server)!, registry: .coffee, theme: Theme(accent: .brown), controller: hyper)
        // Links to the server, once it vouches for the app: see docs/links.md.
        .onOpenURL { hyper.open($0) }
    }
  }
}

extension Registry {
  /// The coffee shop's own components, on top of the built-in ones.
  static var coffee: Registry {
    var registry = Registry(catalog: "coffee/1")
    registry.icon("cup", systemName: "cup.and.saucer")

    registry.component("drink-card") { node in
      DrinkCard(
        name: node.string("name") ?? "", note: node.string("note") ?? "", price: node.string("price") ?? "",
        color: Color(hex: node.string("color")), isFavorite: node.bool("favorite"))
    }
    registry.component("drink-hero") { node in
      DrinkHero(color: Color(hex: node.string("color")), price: node.string("price") ?? "")
    }
    registry.component("order-progress") { node in
      OrderProgress(step: node.int("step") ?? 0, label: node.string("label") ?? "")
    }
    registry.input("cup-size", default: { _ in "m" }) { node in
      CupSizePicker(size: node.value)
    }
    return registry
  }
}
