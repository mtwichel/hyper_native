#if os(iOS) || os(macOS)
  import AudioToolbox
  import SwiftUI

  /// Gives a `Signal` to the user. The system's settings decide whether anything comes of it.
  @MainActor
  final class Signals {
    private let sounds: [String: URL]
    private var ids: [String: SystemSoundID] = [:]
    #if os(iOS)
      private let generator = UINotificationFeedbackGenerator()
    #endif

    init(sounds: [String: URL]) { self.sounds = sounds }

    func give(_ signal: Signal) {
      #if os(iOS)
        switch signal.haptic {
        case .success: generator.notificationOccurred(.success)
        case .warning: generator.notificationOccurred(.warning)
        case .error: generator.notificationOccurred(.error)
        case nil: break
        }
      #endif
      // As the system's own sounds: silent when the phone is, and on top of any music.
      if let id = signal.sound.flatMap(id) { AudioServicesPlaySystemSound(id) }
    }

    /// Nil for a sound that this version of the app lacks.
    private func id(_ name: String) -> SystemSoundID? {
      if let id = ids[name] { return id }
      var id = SystemSoundID()
      guard let url = sounds[name], AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr else { return nil }
      ids[name] = id
      return id
    }
  }
#endif
