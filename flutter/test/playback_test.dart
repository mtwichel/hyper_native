import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/playback.dart';

/// PlaybackTests.swift and PlaybackTest.kt have the same tests.
void main() {
  test('one that starts by itself plays only in view', () {
    final playback = Playback(isAutomatic: true);
    expect(playback.follow(isVisible: false, isPlaying: false), isNull);
    expect(playback.follow(isVisible: true, isPlaying: false), PlaybackAction.play);
    expect(playback.follow(isVisible: true, isPlaying: true), isNull);
    expect(playback.follow(isVisible: false, isPlaying: true), PlaybackAction.pause);
    expect(playback.follow(isVisible: true, isPlaying: false), PlaybackAction.play);
  });

  test('one that the user paused stays so', () {
    final playback = Playback(isAutomatic: true)..follow(isVisible: true, isPlaying: false);
    expect(playback.follow(isVisible: false, isPlaying: false), isNull);
    expect(playback.follow(isVisible: true, isPlaying: false), isNull);
  });

  test('one that the user started pauses out of view and waits', () {
    final playback = Playback(isAutomatic: false);
    expect(playback.follow(isVisible: true, isPlaying: false), isNull);
    expect(playback.follow(isVisible: false, isPlaying: true), PlaybackAction.pause);
    expect(playback.follow(isVisible: true, isPlaying: false), isNull);
  });

  test('nothing starts by itself with less motion', () {
    expect(Playback(isAutomatic: true, movesLess: true).follow(isVisible: true, isPlaying: false), isNull);
  });

  test('a time has hours only when it needs them', () {
    expect([-1, 9, 65, 3661].map((seconds) => clock(Duration(seconds: seconds))), [
      '0:00',
      '0:09',
      '1:05',
      '1:01:01',
    ]);
  });
}
