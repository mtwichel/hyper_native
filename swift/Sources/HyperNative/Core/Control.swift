import Foundation

enum OpenStyle: String {
  case push, sheet, cover, replace, browser
}

enum CloseScope: String {
  case screen, sheet, root
}

enum Trigger: Equatable {
  case tap, change, appear
  case every(seconds: Double)
  /// Once, that long after the element arrived.
  case after(seconds: Double)

  init?(_ text: String) {
    switch text {
    case "tap": self = .tap
    case "change": self = .change
    case "appear": self = .appear
    default:
      guard text.hasPrefix("every ") || text.hasPrefix("after "), text.hasSuffix("s"),
        let seconds = Double(text.dropFirst(6).dropLast()), (0.5...1e9).contains(seconds)
      else { return nil }
      self = text.hasPrefix("every ") ? .every(seconds: seconds) : .after(seconds: seconds)
    }
  }
}

extension Element {
  private static let methods = ["get", "post", "put", "patch", "delete"]

  var request: (method: String, url: String)? {
    for method in Self.methods {
      if let url = attributes[method] { return (method.uppercased(), url) }
    }
    return nil
  }

  var open: OpenStyle? { attributes["open"].flatMap(OpenStyle.init) }
  var close: CloseScope? { attributes["close"].flatMap(CloseScope.init) }
  /// What the answer to its request may close, which has to be asked about first.
  var guardScope: CloseScope? {
    guard tag != "form", request != nil, close == nil, attributes["submit"] == nil else { return nil }
    return attributes["guard"].flatMap(CloseScope.init)
  }
  /// Whether it has something for the system's share sheet, with no request.
  var isShared: Bool { attributes["share"] != nil || attributes["share-url"] != nil }
  /// Text for the clipboard, with no request.
  var copy: String? { attributes["copy"] }
  var asksForPush: Bool { attributes["ask"] == "push" }
  var trigger: Trigger? { attributes["trigger"].flatMap(Trigger.init) }

  /// Whether the server has turned it off. That goes for nothing inside it.
  var isDisabled: Bool { attributes["disabled"] == "true" }

  /// Whether the server says that it is chosen.
  var isSelected: Bool { attributes["selected"] == "true" }

  /// Whether it shows that it is selected before the server has answered.
  var selectsItself: Bool { attributes["select"] == "true" && request != nil }

  /// Whether a tap on this element does something.
  var isTappable: Bool {
    guard trigger == nil || trigger == .tap else { return false }
    return tag != "form" && tag != "countdown"
      && (request != nil || close != nil || isShared || copy != nil || asksForPush || attributes["submit"] != nil)
  }
}
