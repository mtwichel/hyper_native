import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_server.dart';

/// video.test.ts has the same tests.
void main() {
  late FakeServer server;
  late FakePlayers players;

  setUp(() {
    server = FakeServer()..on('GET /', '<app href="/home"/>');
    VideoPlayerPlatform.instance = players = FakePlayers();
  });

  Future<void> show(WidgetTester tester, String xml, {bool movesLess = false}) async {
    server.on('GET /home', '<screen title="Home">$xml</screen>');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: movesLess),
          child: child!,
        ),
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await settle(tester);
  }

  testWidgets('a video waits for the user, and loads nothing while it has a poster', (tester) async {
    await show(tester, '<video src="/a.mp4" poster="/a.png" label="A" ratio="2"/>');
    expect(players.sources, isEmpty);
    expect(tester.getSize(find.byType(AspectRatio)).aspectRatio, 2);
    await tester.tap(find.bySemanticsLabel('Play'));
    await settle(tester);
    expect(
      [players.sources, players.playing, players.volume],
      [
        ['http://shop.test/a.mp4'],
        {1},
        1.0,
      ],
    );
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    expect(players.playing, isEmpty);
    await end(tester);
  });

  testWidgets('one that starts by itself has no sound, and plays only in view', (tester) async {
    await show(
      tester,
      '<video src="/a.mp4" autoplay="true" loop="true"/><column padding="2000"><text>End</text></column>',
    );
    expect(
      [players.playing, players.volume, players.loops],
      [
        {1},
        0.0,
        true,
      ],
    );
    await scroll(tester, 1500);
    expect(players.playing, isEmpty);
    await scroll(tester, -1500);
    expect(players.playing, {1});
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    await scroll(tester, 1500);
    await scroll(tester, -1500);
    expect(players.playing, isEmpty);
    await end(tester);
  });

  testWidgets('in a list it pauses out of view and stays where it was', (tester) async {
    final rows = [for (var row = 0; row < 60; row++) '<item title="Row $row"/>'].join();
    await show(tester, '<list><video src="/a.mp4" autoplay="true"/>$rows</list>');
    expect(players.playing, {1});
    await scroll(tester, 1800);
    expect([players.playing, players.gone], [<int>{}, <int>{}]);
    await scroll(tester, -1800);
    expect(players.playing, {1});
    await end(tester);
    expect(players.gone, {1});
  });

  testWidgets('a sheet pauses what is under it', (tester) async {
    server.on('GET /more', '<screen title="More"><button label="Done" close="sheet"/></screen>');
    await show(
      tester,
      '<video src="/a.mp4" autoplay="true"/><button label="More" get="/more" open="sheet"/>',
    );
    await tester.tap(find.text('More'));
    await settle(tester);
    expect(players.playing, isEmpty);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(players.playing, {1});
    await end(tester);
  });

  testWidgets('it plays on when anything but its address changes', (tester) async {
    server
      ..on('POST /label', '<response><update target="#v" label="B"/></response>')
      ..on('POST /other', '<response><update target="#v" src="/b.mp4"/></response>');
    await show(
      tester,
      '<video id="v" src="/a.mp4" ratio="3" autoplay="true"/><button label="One" post="/label"/><button label="Two" post="/other"/>',
    );
    await tester.tap(find.text('One'));
    await settle(tester);
    expect(
      [players.playing, players.sources.length],
      [
        {1},
        1,
      ],
    );
    await tester.tap(find.text('Two'));
    await settle(tester);
    expect(
      [players.playing, players.gone, players.sources.last],
      [
        {2},
        {1},
        'http://shop.test/b.mp4',
      ],
    );
    await end(tester);
  });

  testWidgets('with a request it has no controls, and a tap sends that', (tester) async {
    server.on('GET /film', '<screen title="Film"/>');
    await show(tester, '<video src="/a.mp4" label="A" get="/film" open="push"/>');
    expect(find.bySemanticsLabel('Play'), findsNothing);
    await tester.tap(find.byType(AspectRatio));
    await settle(tester);
    expect(find.text('Film'), findsWidgets);
    await end(tester);
  });

  testWidgets('full screen has the same video, and it goes on', (tester) async {
    await show(tester, '<video src="/a.mp4" autoplay="true"/>');
    await tester.tap(find.byTooltip('Full screen'));
    await settle(tester);
    expect(
      [players.playing, players.sources.length],
      [
        {1},
        1,
      ],
    );
    await tester.tap(find.byTooltip('Leave full screen'));
    await settle(tester);
    expect(players.playing, {1});
    expect(find.byTooltip('Full screen'), findsOneWidget);
    await end(tester);
  });

  testWidgets('one that can\'t be played says so, and with less motion none starts', (tester) async {
    await show(tester, '<video src="file:///etc/hosts"/>');
    expect(find.byIcon(Icons.videocam_off_outlined), findsOneWidget);
    await end(tester);
    await show(tester, '<video src="/a.mp4" autoplay="true"/>', movesLess: true);
    expect(players.playing, isEmpty);
    await end(tester);
  });
}

/// Not `pumpAndSettle`, since a video never does.
Future<void> settle(WidgetTester tester) async {
  for (var frame = 0; frame < 12; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  // The end of a player takes real time.
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

Future<void> scroll(WidgetTester tester, double by) async {
  final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  position.jumpTo(position.pixels + by);
  await settle(tester);
}

/// Before the test ends, so that no timer is left.
Future<void> end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 4));
  await settle(tester);
}

class FakePlayers extends VideoPlayerPlatform {
  final sources = <String?>[];
  final playing = <int>{};
  final gone = <int>{};
  double volume = 1;
  bool loops = false;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource.uri);
    return sources.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 90),
      size: const Size(160, 90),
    ),
  );
  @override
  Future<void> dispose(int playerId) async {
    playing.remove(playerId);
    gone.add(playerId);
  }

  @override
  Future<void> play(int playerId) async => playing.add(playerId);
  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> setVolume(int playerId, double volume) async => this.volume = volume;
  @override
  Future<void> setLooping(int playerId, bool looping) async => loops = looping;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox.expand();
}
