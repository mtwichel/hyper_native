import HyperNative
import SwiftUI

@main
struct __TARGET__App: App {
  /// The SERVER_URL build setting, which run.sh can change.
  private let server = Bundle.main.object(forInfoDictionaryKey: "ServerURL") as! String
  private let hyper = HyperController()

  var body: some Scene {
    WindowGroup {
      HyperView(url: URL(string: server)!, registry: .app, controller: hyper)
        // Links to the server, once it vouches for the app:
        // https://github.com/mtwichel/hyper_native/blob/main/docs/links.md
        .onOpenURL { hyper.open($0) }
    }
  }
}

extension Registry {
  /// This app's own components, on top of the built-in ones.
  static var app: Registry {
    // Make this a `var` to register components.
    let registry = Registry(catalog: "__SLUG__/1")
    return registry
  }
}
