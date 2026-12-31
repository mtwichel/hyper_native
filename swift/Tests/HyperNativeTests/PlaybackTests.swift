import Testing

@testable import HyperNative

/// PlaybackTest.kt and playback_test.dart have the same tests.
struct PlaybackTests {
  @Test func oneThatStartsByItselfPlaysOnlyInView() {
    var playback = Playback(isAutomatic: true)
    #expect(playback.follow(isVisible: false, isPlaying: false) == nil)
    #expect(playback.follow(isVisible: true, isPlaying: false) == .play)
    #expect(playback.follow(isVisible: true, isPlaying: true) == nil)
    #expect(playback.follow(isVisible: false, isPlaying: true) == .pause)
    #expect(playback.follow(isVisible: true, isPlaying: false) == .play)
  }

  @Test func oneThatTheUserPausedStaysSo() {
    var playback = Playback(isAutomatic: true)
    _ = playback.follow(isVisible: true, isPlaying: false)
    #expect(playback.follow(isVisible: false, isPlaying: false) == nil)
    #expect(playback.follow(isVisible: true, isPlaying: false) == nil)
  }

  @Test func oneThatTheUserStartedPausesOutOfViewAndWaits() {
    var playback = Playback(isAutomatic: false)
    #expect(playback.follow(isVisible: true, isPlaying: false) == nil)
    #expect(playback.follow(isVisible: false, isPlaying: true) == .pause)
    #expect(playback.follow(isVisible: true, isPlaying: false) == nil)
  }

  @Test func nothingStartsByItselfWithLessMotion() {
    var playback = Playback(isAutomatic: true, movesLess: true)
    #expect(playback.follow(isVisible: true, isPlaying: false) == nil)
  }
}
