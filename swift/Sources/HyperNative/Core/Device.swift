import Foundation

/// What every request says about the app and the device, so that the first screen can already fit both.
struct Device: Equatable {
  var version: String?
  var build: String?
  /// Such as `Europe/Paris`.
  var timeZone: String?
  /// Best first, such as `fr-CA`.
  var languages: [String] = []

  static var platform: String {
    #if os(macOS)
      "macos"
    #else
      "ios"
    #endif
  }

  static var current: Device {
    let info = Bundle.main.infoDictionary
    return Device(
      version: info?["CFBundleShortVersionString"] as? String, build: info?["CFBundleVersion"] as? String,
      // The other one would stay the same until the next launch.
      timeZone: TimeZone.autoupdatingCurrent.identifier, languages: Locale.preferredLanguages)
  }

  func headers(platform: String, canPush: Bool = false, canRemind: Bool = false) -> [String: String] {
    var headers = ["Hyper-Client": platform]
    for (name, value) in [("version", version), ("build", build)] {
      let value = (value ?? "").filter { $0.isASCII && $0 >= " " && $0 != "\u{7F}" && $0 != "\"" && $0 != "\\" }
      if !value.isEmpty { headers["Hyper-Client"]! += "; \(name)=\"\(value)\"" }
    }
    if canPush { headers["Hyper-Client"]! += "; push" }
    if canRemind { headers["Hyper-Client"]! += "; reminders" }
    headers["Hyper-Time-Zone"] = timeZone
    if !languages.isEmpty {
      // The first one counts most: fr-CA, en;q=0.9
      headers["Accept-Language"] = languages.prefix(9).enumerated().map { index, language in
        index == 0 ? language : "\(language);q=0.\(10 - index)"
      }.joined(separator: ", ")
    }
    return headers
  }
}
