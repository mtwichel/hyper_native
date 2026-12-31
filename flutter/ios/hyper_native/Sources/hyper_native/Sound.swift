import AudioToolbox

@MainActor private var sounds: [String: SystemSoundID] = [:]

/// Plays a file as the system does its own sounds: silent when the phone is, and on top of any music.
@MainActor func playSound(_ path: String) {
  if let id = sounds[path] { return AudioServicesPlaySystemSound(id) }
  // The first one takes long enough to be seen.
  DispatchQueue.global().async {
    var id = SystemSoundID()
    guard AudioServicesCreateSystemSoundID(URL(fileURLWithPath: path) as CFURL, &id) == noErr else { return }
    let new = id
    DispatchQueue.main.async {
      sounds[path] = new
      AudioServicesPlaySystemSound(new)
    }
  }
}
