import HyperNative
import StripePaymentSheet
import SwiftUI

@main
struct PaymentsApp: App {
  /// The SERVER_URL build setting, which run.sh can change.
  private let server = Bundle.main.object(forInfoDictionaryKey: "ServerURL") as! String
  private let hyper = HyperController()

  var body: some Scene {
    WindowGroup {
      HyperView(url: URL(string: server)!, registry: .payments, controller: hyper)
        // A bank's app or page comes back here. The rest are links to the server.
        .onOpenURL { if !StripeAPI.handleURLCallback(with: $0) { hyper.open($0) } }
    }
  }
}

extension Registry {
  static var payments: Registry {
    var registry = Registry(catalog: "payments/1")
    registry.component("payment-button", handlesTaps: true) { node in
      PaymentButton(
        label: node.string("label") ?? "Pay", merchant: node.string("merchant") ?? "",
        publishableKey: node.string("publishable-key") ?? "", clientSecret: node.string("client-secret") ?? "",
        isBusy: node.isBusy, onFinish: node.perform)
    }
    return registry
  }
}
