/// When a video plays by itself: only while the user can see it.
struct Playback {
  enum Action { case play, pause }

  /// Whether it goes on by itself once it is back in view.
  private let isAutomatic: Bool
  private var isWaiting: Bool

  /// With `movesLess`, the user has asked the device for less motion.
  init(isAutomatic: Bool, movesLess: Bool = false) {
    self.isAutomatic = isAutomatic
    isWaiting = isAutomatic && !movesLess
  }

  /// What to do after a change. One that the user paused stays so.
  mutating func follow(isVisible: Bool, isPlaying: Bool) -> Action? {
    if !isVisible {
      guard isPlaying else { return nil }
      isWaiting = isAutomatic
      return .pause
    }
    guard isWaiting else { return nil }
    isWaiting = false
    return .play
  }
}
