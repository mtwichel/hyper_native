enum PlaybackAction { play, pause }

/// When a video plays by itself: only while the user can see it.
class Playback {
  /// With [movesLess], the user has asked the device for less motion.
  Playback({required this.isAutomatic, bool movesLess = false}) : _isWaiting = isAutomatic && !movesLess;

  /// Whether it goes on by itself once it is back in view.
  final bool isAutomatic;
  bool _isWaiting;

  /// What to do after a change. One that the user paused stays so.
  PlaybackAction? follow({required bool isVisible, required bool isPlaying}) {
    if (!isVisible) {
      if (!isPlaying) return null;
      _isWaiting = isAutomatic;
      return PlaybackAction.pause;
    }
    if (!_isWaiting) return null;
    _isWaiting = false;
    return PlaybackAction.play;
  }
}

/// A time in a video, such as `1:05`.
String clock(Duration time) {
  final seconds = time.isNegative ? 0 : time.inSeconds;
  String two(int number) => '$number'.padLeft(2, '0');
  final (hours, minutes) = (seconds ~/ 3600, seconds ~/ 60 % 60);
  return hours > 0 ? '$hours:${two(minutes)}:${two(seconds % 60)}' : '$minutes:${two(seconds % 60)}';
}
