#if os(iOS) || os(macOS)
  import AudioToolbox
  import SwiftUI

  /// Gives a `Signal` to the user. The system's settings decide whether anything comes of it.
  @MainActor
  final class Signals {
    private let sounds: [String: URL]
    private var ids: [URL: SystemSoundID] = [:]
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
      if let url = signal.sound.flatMap({ sounds[$0] }) { play(url) }
    }

    private func play(_ url: URL) {
      if let id = ids[url] { return AudioServicesPlaySystemSound(id) }
      Task {
        // The first one takes long enough to be seen.
        let id = await Task.detached {
          var id = SystemSoundID()
          return AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr ? id : nil
        }.value
        guard let id else { return }
        ids[url] = id
        AudioServicesPlaySystemSound(id)
      }
    }
  }
#endif
