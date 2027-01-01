/// What the client itself says, in English until the app gives its own words. Everything else comes from the server.
///
/// ```swift
/// HyperView(url: url, registry: .app, words: Words { $0.retry = String(localized: "Try again") })
/// ```
public struct Words: Sendable {
  // Messages
  public var unreachable = "Can't reach the server. Check your connection and try again."
  public var somethingWrong = "Something went wrong. Please try again."
  public var uploadFailed = "The file could not be uploaded. Please try again."
  public var tooLarge = "That is too large to send."
  public var fileTooLarge: @Sendable (_ size: String) -> String = { "That file is too large. Choose one of at most \($0)." }
  /// A size under 1 KB, for `fileTooLarge`.
  public var bytes: @Sendable (_ count: Int) -> String = { "\($0) bytes" }
  public var fileNotOpened = "That file could not be opened. Please try again."
  public var showingOld: @Sendable (_ time: String) -> String = { "Can't reach the server. Showing what was here at \($0)." }
  public var loadFailed = "Couldn't load this"
  public var signInNotOpened = "Couldn't open the page to sign in."
  public var signInFailed = "Signing in didn't work. Please try again."
  public var noApp = "No app on this device can open this."
  public var copied = "Copied"

  // Buttons
  public var retry = "Try again"
  public var ok = "OK"
  public var cancel = "Cancel"
  public var done = "Done"
  public var back = "Back"
  public var close = "Close"
  public var discard = "Discard"
  public var reload = "Reload"
  public var choose = "Choose"
  public var clear: @Sendable (_ label: String) -> String = { "Clear \($0)" }
  public var photoLibrary = "Photo library"
  public var files = "Files"
  public var chooseFile = "Choose a file"
  public var removeFile = "Remove file"
  public var search = "Search"
  public var add = "Add"
  public var addValue: @Sendable (_ text: String) -> String = { "Add “\($0)”" }
  public var remove: @Sendable (_ label: String) -> String = { "Remove \($0)" }

  // Read aloud
  public var selected = "Selected"
  public var expanded = "Expanded"
  public var collapsed = "Collapsed"
  public var sending = "Sending"
  public var image = "Image"
  public var openFullScreen = "Opens full screen"
  public var play = "Play"
  public var timeLeft = "Time left"
  /// How long a `<countdown>` still takes. What is 0 can be left out. With hours, the seconds are 0.
  public var duration: @Sendable (_ hours: Int, _ minutes: Int, _ seconds: Int) -> String = { englishDuration($0, $1, $2) }
  public var suggestions: @Sendable (_ count: Int) -> String = { $0 == 1 ? "1 suggestion" : "\($0) suggestions" }
  public var qrCode = "QR code"
  public var barcode = "Barcode"
  public var map = "Map"
  public var pin = "Pin"

  public init() {}

  /// Changes some words, and leaves the rest in English.
  public init(_ change: (inout Words) -> Void) { change(&self) }
}

/// Such as `1 minute 30 seconds`.
private func englishDuration(_ hours: Int, _ minutes: Int, _ seconds: Int) -> String {
  let parts = [(hours, "hour"), (minutes, "minute"), (seconds, "second")].filter { $0.0 > 0 }
  let words = parts.map { "\($0) \($1)\($0 == 1 ? "" : "s")" }
  return words.isEmpty ? "0 seconds" : words.joined(separator: " ")
}
