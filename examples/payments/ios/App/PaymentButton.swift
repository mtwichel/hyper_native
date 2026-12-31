import StripePaymentSheet
import SwiftUI

/// Opens Stripe's own sheet, which takes the card or Apple Pay, and any step the bank asks for.
/// The card goes from there to Stripe, and never through this view.
struct PaymentButton: View {
  let label: String
  let merchant: String
  let publishableKey: String
  let clientSecret: String
  /// Whether the server is being asked how the payment went.
  let isBusy: Bool
  let onFinish: () -> Void

  @State private var isPaying = false
  @State private var sheet: PaymentSheet?

  var body: some View {
    Button(action: pay) {
      Group {
        if isBusy { ProgressView() } else { Text(label) }
      }
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.borderedProminent)
    .controlSize(.large)
    .disabled(isPaying || isBusy || clientSecret.isEmpty)
  }

  private func pay() {
    guard !isPaying, let presenter = UIApplication.shared.topViewController else { return }
    var configuration = PaymentSheet.Configuration()
    configuration.apiClient = STPAPIClient(publishableKey: publishableKey)
    configuration.merchantDisplayName = merchant
    configuration.returnURL = "payments-example://stripe-redirect"
    if let id = Bundle.main.object(forInfoDictionaryKey: "AppleMerchantID") as? String, !id.isEmpty {
      configuration.applePay = .init(merchantId: id, merchantCountryCode: "US")
    }
    let sheet = PaymentSheet(paymentIntentClientSecret: clientSecret, configuration: configuration)
    self.sheet = sheet
    isPaying = true
    sheet.present(from: presenter) { result in
      isPaying = false
      self.sheet = nil
      switch result {
      case .canceled: break
      // The server asks Stripe, also after an error: an earlier try may have gone through.
      case .completed, .failed: onFinish()
      }
    }
  }
}

extension UIApplication {
  fileprivate var topViewController: UIViewController? {
    let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    var top = scene?.keyWindow?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}
