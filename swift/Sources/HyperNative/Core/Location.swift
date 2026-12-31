import Foundation

/// What the device says when a control asks where the user is.
enum Location: Equatable {
  /// `accuracy` is how far from there the user may be, in meters.
  case granted(latitude: Double, longitude: Double, accuracy: Double)
  case denied
  /// The device can't tell, or the app was built without it.
  case unavailable

  /// For `Hyper-Location`. If not `precise`, to two decimals, which is about a kilometer.
  func header(isPrecise: Bool) -> String {
    switch self {
    case .granted(let latitude, let longitude, let accuracy):
      let degrees = isPrecise ? "%.6f" : "%.2f"
      // What rounding adds.
      let meters = max(0, accuracy) + (isPrecise ? 0 : 800)
      return "granted; latitude=\(String(format: degrees, latitude)); longitude=\(String(format: degrees, longitude)); "
        + "accuracy=\(String(format: "%.0f", meters))"
    case .denied: return "denied"
    case .unavailable: return "unavailable"
    }
  }
}

extension Element {
  var asksForPreciseLocation: Bool { self["ask"] == "precise-location" }
  var asksForLocation: Bool { self["ask"] == "location" || asksForPreciseLocation }

  /// Whether only the user runs it, and never the app by itself.
  var isRunByHand: Bool { delay == nil && (trigger == nil || trigger == .tap || trigger == .change) }
}
