#if os(iOS) || os(macOS)
  import CoreLocation
  import OSLog

  /// Asks the system where the user is, and the user whether it may.
  @MainActor
  final class Locator: NSObject, CLLocationManagerDelegate {
    private let info: [String: Any]
    private var manager: CLLocationManager?
    private var deciding: [CheckedContinuation<Void, Never>] = []
    private var locating: [CheckedContinuation<Location, Never>] = []

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) { self.info = info }

    func locate(isPrecise: Bool) async -> Location {
      guard info["NSLocationWhenInUseUsageDescription"] != nil || info["NSLocationUsageDescription"] != nil else {
        Logger(subsystem: "HyperNative", category: "location")
          .error("The app needs NSLocationWhenInUseUsageDescription in its Info.plist.")
        return .unavailable
      }
      // It may take a while.
      guard await Task.detached(operation: { CLLocationManager.locationServicesEnabled() }).value else {
        return .unavailable
      }
      let manager = manager ?? CLLocationManager()
      self.manager = manager
      manager.delegate = self
      if manager.authorizationStatus == .notDetermined {
        await withCheckedContinuation {
          deciding.append($0)
          manager.requestWhenInUseAuthorization()
        }
      }
      switch manager.authorizationStatus {
      case .denied: return .denied
      case .restricted, .notDetermined: return .unavailable
      default: break
      }
      if isPrecise, manager.accuracyAuthorization == .reducedAccuracy,
        let reasons = info["NSLocationTemporaryUsageDescriptionDictionary"] as? [String: Any],
        reasons["precise-location"] != nil
      {
        // Without it, the answer says how far off it is.
        try? await manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "precise-location")
      }
      manager.desiredAccuracy = isPrecise ? kCLLocationAccuracyBest : kCLLocationAccuracyReduced
      return await withCheckedContinuation {
        locating.append($0)
        manager.requestLocation()
      }
    }

    private func finish(_ location: Location) {
      let waiting = locating
      locating = []
      for each in waiting { each.resume(returning: location) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
      MainActor.assumeIsolated {
        // It also comes when nothing has been decided yet.
        guard self.manager?.authorizationStatus != .notDetermined else { return }
        let waiting = deciding
        deciding = []
        for each in waiting { each.resume() }
      }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
      guard let last = locations.last else { return }
      let location = Location.granted(
        latitude: last.coordinate.latitude, longitude: last.coordinate.longitude, accuracy: last.horizontalAccuracy)
      MainActor.assumeIsolated { finish(last.horizontalAccuracy < 0 ? .unavailable : location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
      let isDenied = (error as? CLError)?.code == .denied
      MainActor.assumeIsolated { finish(isDenied ? .denied : .unavailable) }
    }
  }
#endif
