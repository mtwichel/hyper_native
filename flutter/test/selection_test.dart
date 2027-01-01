import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same rules as selection.test.ts, SelectionTests.swift and SelectionTest.kt.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  testWidgets('what is selected looks and sounds so, and an update changes it', (tester) async {
    final semantics = tester.ensureSemantics();
    server
      ..on(
        'GET /home',
        '''
        <screen><chip id="a" selected="true" icon="home" put="/x">A</chip><card id="b" selected="false" put="/x"><text>B</text></card>
        <item id="c" title="C" selected="true" put="/x"/><item title="D" put="/x"/>
        <card id="e" selected="true" put="/x"><text>E</text><button label="Inside" put="/x"/></card><button label="Flip" post="/flip"/></screen>''',
      )
      ..on('POST /flip', '''
        <response><update target="#a" selected="false"/><update target="#b" selected="true"/>
        <update target="#c" selected="false"/><update target="#e" selected="false"/></response>''');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    List<Tristate> selected() => [
      for (final label in ['A', 'B', 'C', 'D', 'E'])
        tester.getSemantics(find.text(label)).getSemanticsData().flagsCollection.isSelected,
    ];
    const yes = Tristate.isTrue, no = Tristate.isFalse, none = Tristate.none;
    expect(selected(), [yes, no, yes, none, yes]);
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    await tester.tap(find.text('Flip'));
    await tester.pumpAndSettle();
    expect(selected(), [no, yes, no, none, no]);
    expect(find.byIcon(Icons.check), findsNWidgets(1));
    semantics.dispose();
  });

  group('a control that selects itself', () {
    late HyperApp app;
    Screen visible() => app.visibleScreen!;
    Element element(String id) => visible().content!.first((each) => each.id == id)!;
    Future<void> wait(int time) => Future<void>.delayed(Duration(milliseconds: time));

    /// An app with one screen.
    Future<void> start() async {
      server.on(
        'GET /home',
        '''
      <screen><chip id="a" put="/size/a" select="true" group="size" selected="true">A</chip>
      <chip id="b" put="/size/b" select="true" group="size">B</chip><chip id="c" put="/size/c" select="true" group="size">C</chip>
      <chip id="d" put="/size/d" select="true">D</chip><chip id="n" put="/size/n" selected="false">N</chip>
      <chip id="f" get="/list/f" target="#list" select="true" group="list">F</chip>
      <chip id="g" get="/list/g" target="#list" select="true" group="list">G</chip><text id="list">All</text></screen>''',
      );
      app = HyperApp(
        cache: ScreenCache(MemoryStorage()),
        home: Uri.parse('http://shop.test/'),
        transport: server,
        inputs: Registry().inputs,
        catalogs: ['core/1'],
      );
      await app.start();
      server.requests.clear();
    }

    /// Those that look selected.
    String selected() => [
      for (final id in ['a', 'b', 'c', 'd', 'n', 'f', 'g'])
        if (visible().guesses.isSelected(element(id))) id.toUpperCase(),
    ].join();
    String list() => element('list').text;
    Future<void> press(String id) {
      unawaited(app.tap(element(id), visible()));
      return wait(5);
    }

    /// Holds the next answer to a request back until it is let go.
    Future<void> Function() hold(String request) {
      final held = Completer<void>();
      server.during[request] = () => held.future;
      return () {
        held.complete();
        return wait(30);
      };
    }

    test('does so at the tap, and the last one of its group no longer is', () async {
      final requests = [
        for (final id in ['b', 'd', 'n']) 'PUT /size/$id',
      ];
      for (final each in requests) {
        server.on(each, '', status: 204);
      }
      await start();
      final held = requests.map(hold).toList();
      await press('b');
      expect(selected(), 'B');
      await press('d');
      await press('n');
      expect(selected(), 'BD');
      for (final letGo in held) {
        await letGo();
      }
      expect(selected(), 'BD');
      await press('d');
      expect(selected(), 'B');
    });

    test('brings back what was selected when it fails, and says so', () async {
      server.on('PUT /size/b', '', status: 500);
      await start();
      final letGo = hold('PUT /size/b');
      await press('b');
      expect(selected(), 'B');
      await letGo();
      expect(selected(), 'A');
      expect(visible().errorMessage, isNotNull);
    });

    test('gives way to what the server answers', () async {
      server.on('PUT /size/b', '''
        <response><update target="#b" selected="false"/><update target="#c" selected="true"/></response>''');
      await start();
      await press('b');
      await wait(30);
      expect(selected(), 'C');
    });

    test('counts if it is the last of several quick taps, for the server too', () async {
      server
        ..on('PUT /size/b', '''
          <response><update target="#a" selected="false"/><update target="#b" selected="true"/></response>''')
        ..on('PUT /size/c', '', status: 204);
      await start();
      final (first, last) = (hold('PUT /size/b'), hold('PUT /size/c'));
      await press('b');
      await press('c');
      expect(selected(), 'C');
      expect(server.requests, ['PUT /size/b']);
      await first();
      expect(selected(), 'C');
      expect(server.requests, ['PUT /size/b', 'PUT /size/c']);
      await last();
      expect(selected(), 'C');
    });

    test('leaves the one before when it fails as the last, and an earlier failure does not matter', () async {
      server
        ..on('PUT /size/b', '', status: 204)
        ..on('PUT /size/c', '', status: 500);
      await start();
      var letGo = hold('PUT /size/b');
      await press('b');
      await press('c');
      await letGo();
      expect(selected(), 'B');
      expect(visible().errorMessage, isNotNull);
      await start();
      letGo = hold('PUT /size/c');
      await press('c');
      await press('b');
      await letGo();
      expect(selected(), 'B');
      expect(visible().errorMessage, isNull);
    });

    test('ignores an answer that comes after that of a later tap', () async {
      server
        ..on('GET /list/f', '<text id="list">Only F</text>')
        ..on('GET /list/g', '<text id="list">Only G</text>');
      await start();
      final letGo = hold('GET /list/f');
      await press('f');
      await press('g');
      await wait(30);
      expect((selected(), list()), ('AG', 'Only G'));
      await letGo();
      expect((selected(), list()), ('AG', 'Only G'));
    });
  });
}
