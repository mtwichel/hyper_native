import AudioToolbox

@MainActor private var sounds: [String: SystemSoundID] = [:]

/// Plays a file as the system does its own sounds: silent when the phone is, and on top of any music.
@MainActor func playSound(_ path: String) {
  if sounds[path] == nil {
    var id = SystemSoundID()
    guard AudioServicesCreateSystemSoundID(URL(fileURLWithPath: path) as CFURL, &id) == noErr else { return }
    sounds[path] = id
  }
  sounds[path].map(AudioServicesPlaySystemSound)
}
