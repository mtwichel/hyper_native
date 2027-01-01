import CoreLocation
import Flutter

/// Asks the system where the user is, and the user whether it may. Answers with a map, or with `denied` or `unavailable`.
final class Locator: NSObject, CLLocationManagerDelegate {
  private lazy var manager = CLLocationManager()
  private var isPrecise = false
  private var isDeciding = false
  private var waiting: [FlutterResult] = []

  func locate(isPrecise: Bool, result: @escaping FlutterResult) {
    let info = Bundle.main.infoDictionary ?? [:]
    guard info["NSLocationWhenInUseUsageDescription"] != nil else {
      let message = "The app needs NSLocationWhenInUseUsageDescription in its Info.plist."
      return result(FlutterError(code: "missing", message: message, details: nil))
    }
    waiting.append(result)
    self.isPrecise = self.isPrecise || isPrecise
    guard waiting.count == 1 else { return }
    // It may take a while.
    DispatchQueue.global().async {
      let isOn = CLLocationManager.locationServicesEnabled()
      DispatchQueue.main.async { isOn ? self.start() : self.finish("unavailable") }
    }
  }

  private func start() {
    manager.delegate = self
    guard status == .notDetermined else { return find() }
    isDeciding = true
    manager.requestWhenInUseAuthorization()
  }

  private func find() {
    switch status {
    case .denied: return finish("denied")
    case .restricted, .notDetermined: return finish("unavailable")
    default: break
    }
    guard #available(iOS 14, *) else {
      manager.desiredAccuracy = isPrecise ? kCLLocationAccuracyBest : kCLLocationAccuracyThreeKilometers
      return manager.requestLocation()
    }
    manager.desiredAccuracy = isPrecise ? kCLLocationAccuracyBest : kCLLocationAccuracyReduced
    let reasons = Bundle.main.infoDictionary?["NSLocationTemporaryUsageDescriptionDictionary"] as? [String: Any]
    guard isPrecise, manager.accuracyAuthorization == .reducedAccuracy, reasons?["precise-location"] != nil else {
      return manager.requestLocation()
    }
    // Without it, the answer says how far off it is.
    manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "precise-location") { _ in
      DispatchQueue.main.async { self.manager.requestLocation() }
    }
  }

  private var status: CLAuthorizationStatus {
    if #available(iOS 14, *) { manager.authorizationStatus } else { CLLocationManager.authorizationStatus() }
  }

  private func finish(_ answer: Any) {
    let results = waiting
    (waiting, isPrecise, isDeciding) = ([], false, false)
    for result in results { result(answer) }
  }

  // Before iOS 14, and there also for later ones.
  func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
    // It also comes when nothing has been decided yet.
    guard isDeciding, status != .notDetermined else { return }
    isDeciding = false
    find()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let last = locations.last else { return }
    guard last.horizontalAccuracy >= 0 else { return finish("unavailable") }
    finish([
      "latitude": last.coordinate.latitude, "longitude": last.coordinate.longitude, "accuracy": last.horizontalAccuracy,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finish((error as? CLError)?.code == .denied ? "denied" : "unavailable")
  }
}
