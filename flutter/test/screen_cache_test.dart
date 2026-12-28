import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/cache_storage_files.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/transport.dart';

import 'fake_server.dart';

const most = 'max-age=0, stale-while-revalidate=100, stale-if-error=1000';

/// The same tests as ScreenCacheTests.swift and ScreenCacheTest.kt, in the same order.
void main() {
  late FakeServer server;
  late MemoryStorage storage;
  late DateTime time;
  late HyperApp app;

  /// What `/a` answers from now on.
  void page(String title, String times, {int status = 200}) => server.on(
    'GET /a',
    '<screen title="$title"><text-field name="n"/><text id="t">$title</text></screen>',
    status: status,
    headers: {'cache-control': times, 'etag': '"$title"', 'cache-groups': '"a"'},
  );

  /// Starts the app as if its process had ended.
  Future<void> restart({
    String? restoring,
    Duration patience = const Duration(seconds: 5),
    BearerToken? token,
  }) async {
    app = HyperApp(
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: {'text-field': (_) => ''},
      catalogs: ['core/1'],
      token: token,
      cache: ScreenCache(storage, now: () => time),
      patience: patience,
    );
    await app.start(restoring: restoring);
  }

  setUp(() async {
    time = DateTime(2026);
    storage = MemoryStorage();
    server = FakeServer()
      ..on(
        'GET /',
        '<app><tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/></app>',
        headers: {'cache-control': most, 'etag': '"app"'},
      )
      ..on('GET /more', '<screen title="More"/>')
      ..on('GET /home', '<screen title="Home"><item id="open" get="/a"/></screen>');
    page('A1', 'max-age=60, stale-while-revalidate=100, stale-if-error=1000');
    await restart();
  });

  Screen screen() => app.visibleScreen!;
  String title() => screen().title;
  Element field() => screen().content!.first((each) => each.tag == 'text-field')!;
  String? text() => screen().content?.first((each) => each.id == 't')?.text;

  /// How `/a` was asked for so far.
  List<String> asked() => [
    for (final request in server.requests)
      if (request.startsWith('GET /a')) request,
  ];
  void pass(int seconds) => time = time.add(Duration(seconds: seconds));
  Future<void> open() => app.tap(screen().content!.first((each) => each.id == 'open')!, screen());
  Future<void> back() => app.setPath([], app.tabs[0].layer);
  Future<void> reopen() async {
    await back();
    await open();
  }

  Future<void> perform(String xml) => app.perform(Element.parse(xml.codeUnits), screen());

  test('a fresh copy needs no request', () async {
    await open();
    pass(59);
    await reopen();
    expect(title(), 'A1');
    expect(asked(), hasLength(1));
    // The user asks for it, so the server is asked too.
    await app.load(screen());
    expect(asked(), ['GET /a', 'GET /a 304']);
  });

  test('nothing is kept unless the server says so', () async {
    for (final times in ['', 'no-cache', 'no-store, max-age=60', 'max-age=0', 'private']) {
      page('A1', times);
      final before = asked().length;
      await reopen();
      await reopen();
      expect(asked().skip(before), ['GET /a', 'GET /a'], reason: times);
    }
  });

  test('an older copy shows while a new one loads', () async {
    await open();
    page('A2', most);
    pass(60);
    String? shown;
    server.during['GET /a'] = () async => shown = title();
    await reopen();
    expect(shown, 'A1');
    expect(title(), 'A2');
    expect(screen().outdatedSince, isNull);
  });

  test('typing into a copy is kept', () async {
    await open();
    page('A2', most);
    pass(60);
    server.during['GET /a'] = () async => app.enter('typed', field(), screen());
    await reopen();
    expect(title(), 'A2');
    expect(app.value(field(), screen()), 'typed');
  });

  test('an unchanged screen is not drawn again', () async {
    await open();
    pass(60);
    int? uid;
    server.during['GET /a'] = () async => uid = screen().content?.uid;
    await reopen();
    expect(asked().last, 'GET /a 304');
    expect(uid, isNotNull);
    expect(screen().content?.uid, uid);
    // It counts as new again.
    pass(59);
    await reopen();
    expect(asked(), hasLength(2));
  });

  test('a 304 brings back what the server sent', () async {
    await open();
    server.on('POST /x', '<update target="#t"><text id="t">Changed</text></update>');
    await perform('<button post="/x"/>');
    expect(text(), 'Changed');
    await app.load(screen());
    expect(asked().last, 'GET /a 304');
    expect(text(), 'A1');
  });

  test('with no connection, an old copy says so', () async {
    await open();
    final made = time;
    pass(1059);
    server.isDown = true;
    await reopen();
    expect(title(), 'A1');
    expect(screen().outdatedSince, made);
    // Coming back tries again, however soon.
    server.isDown = false;
    page('A2', most);
    await app.comeBack(after: const Duration(seconds: 1));
    expect(title(), 'A2');
    expect(screen().outdatedSince, isNull);
  });

  test('a copy that is too old is not shown', () async {
    await open();
    pass(1060);
    server.isDown = true;
    await reopen();
    expect(screen().phase, Phase.failed);
    expect(screen().content, isNull);
  });

  test('a server in trouble counts as no connection', () async {
    await open();
    pass(500);
    page('Sorry', 'no-store', status: 503);
    await reopen();
    expect(title(), 'A1');
    expect(screen().outdatedSince, isNotNull);
    // Not when its own answer says that old copies are wrong.
    page('A3', 'max-age=1, stale-if-error=1000, must-revalidate');
    await app.load(screen());
    pass(5);
    server.isDown = true;
    await reopen();
    expect(screen().content, isNull);
  });

  test('a slow server is not waited for', () async {
    await restart(patience: const Duration(milliseconds: 10));
    await open();
    page('A2', most);
    pass(500);
    String? shown;
    server.during['GET /a'] = () async {
      while (screen().content == null) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      shown = title();
      expect(screen().outdatedSince, isNotNull);
    };
    await reopen();
    expect(shown, 'A1');
    expect(title(), 'A2');
    expect(screen().outdatedSince, isNull);
  });

  test("a live screen that can't be refreshed says so", () async {
    page('A1', 'no-store');
    await open();
    final made = time;
    server.isDown = true;
    pass(100);
    await app.load(screen());
    expect(title(), 'A1');
    expect(screen().outdatedSince, made);
  });

  test('a screen that has gone replaces its copy', () async {
    await open();
    pass(60);
    page('Gone', 'no-cache', status: 404);
    await reopen();
    expect(title(), 'Gone');
    server.isDown = true;
    await reopen();
    expect(screen().content, isNull);
  });

  test('a change deletes the copies it names', () async {
    server
      ..on('POST /x', '', status: 204, headers: {'cache-group-invalidation': '"a"'})
      ..on('POST /y', '', status: 204, headers: {'cache-group-invalidation': '"b"'})
      ..on('POST /a', '', status: 204);
    for (final (change, isDeleted) in [('/x', true), ('/y', false), ('/a', true)]) {
      await reopen();
      await back();
      final before = asked().length;
      await perform('<button post="$change"/>');
      await open();
      expect(asked().length > before, isDeleted, reason: change);
    }
  });

  test('an answer from before a change is not kept', () async {
    server.on('POST /x', '', status: 204, headers: {'cache-group-invalidation': '"a"'});
    server.during['GET /a'] = () async {
      await back();
      await perform('<button post="/x"/>');
    };
    await open();
    await open();
    expect(asked(), ['GET /a', 'GET /a']);
  });

  test('the app opens with no connection', () async {
    server.isDown = true;
    pass(500);
    await restart();
    expect([for (final tab in app.tabs) tab.id], ['home', 'more']);
    expect(app.shellError, isNull);
    pass(501);
    await restart();
    expect(app.shellError, isNotNull);
  });

  test('new tabs arrive without moving the user', () async {
    await open();
    final saved = app.save();
    server.on(
      'GET /',
      '<app><tab id="home" title="Start" badge="1" href="/home"/><tab id="new" title="New" href="/new"/></app>',
      headers: {'cache-control': most},
    );
    List<String>? before;
    List<Screen>? path;
    server.during['GET /'] = () async {
      before = [for (final tab in app.tabs) tab.id];
      path = app.tabs[0].layer.path;
    };
    await restart(restoring: saved);
    expect(before, ['home', 'more']);
    expect([for (final tab in app.tabs) tab.id], ['home', 'new']);
    expect(app.tabs[0].element['title'], 'Start');
    expect(app.tabs[0].element['badge'], '1');
    expect(app.tabs[0].layer.path, path);
    expect(path, hasLength(1));
    expect(title(), 'A1');
  });

  test('a selected tab that has gone leads to the first', () async {
    await app.select('more');
    final saved = app.save();
    server.on('GET /', '<app><tab id="home" title="Home" href="/home"/></app>');
    await restart(restoring: saved);
    expect(app.selectedTab, 'home');
    expect(title(), 'Home');
  });

  test('signing in or out empties the cache', () async {
    server
      ..on('POST /sign-out', '<app href="/sign-in"/>')
      ..on('GET /sign-in', '<screen title="Sign in"/>');
    await open();
    expect(storage.files, hasLength(3));
    // An answer for the old user that is still on its way.
    final old = screen();
    server.during['GET /a'] = () => perform('<button post="/sign-out"/>');
    await app.load(old);
    expect(title(), 'Sign in');
    expect(storage.files.keys, ['index.json']);
    server.isDown = true;
    await restart();
    expect(app.shellError, isNotNull);
  });

  test('a 401 at the start replaces a copied shell', () async {
    server
      ..on('GET /sign-in', '<screen title="Sign in"/>')
      ..accepts = (_) => false;
    await restart();
    expect(app.tabs, isEmpty);
    expect(title(), 'Sign in');
    expect(storage.files.keys, ['index.json']);
  });

  test('copies go with the token', () async {
    String? token = 'one';
    await restart(token: (_) => token);
    await open();
    server.isDown = true;
    await restart(token: (_) => token);
    expect(app.shellError, isNull);
    token = null;
    await restart(token: (_) => token);
    expect(app.shellError, isNotNull);
    expect(storage.files.keys, ['index.json']);
  });

  test("a token that can't be renewed still has a user", () async {
    await restart(token: (_) => 'one');
    await restart(token: (_) => throw Exception('No connection'));
    expect(app.tabs, hasLength(2));
  });

  // Keeping

  test('what was used longest ago goes first', () async {
    final storage = MemoryStorage();
    final cache = ScreenCache(storage, limit: 100, now: () => time);
    await cache.open('1');
    Uri url(String path) => Uri.parse('http://shop.test$path');
    void store(String path, int size, [Map<String, String> headers = const {}]) {
      pass(1);
      final all = {'cache-control': 'max-age=60', ...headers};
      final response = Response(200, url(path), all, List.filled(size, 0));
      cache.store('screen', url(path), response, since: cache.clock, withToken: false);
    }

    store('/1', 40);
    store('/2', 40);
    pass(1);
    await cache.find('screen', url('/1'));
    store('/3', 40);
    store('/4', 101);
    store('/5', 1, {'vary': '*'});
    expect(['/1', '/2', '/3', '/4', '/5'].where((path) => cache.contains('screen', url(path))), ['/1', '/3']);
    expect(storage.files, hasLength(3));
    // The shell and a screen at the same URL are apart, and a part after # is nothing to the server.
    expect(cache.contains('app', url('/1')), isFalse);
    expect(cache.contains('screen', url('/1#top')), isTrue);

    // Made earlier than it arrived.
    store('/1', 10, {'age': '59'});
    pass(1);
    expect(await cache.find('screen', url('/1')), isNull);
    // The clock was moved back.
    pass(-1000);
    expect(await cache.find('screen', url('/3')), isNull);
    pass(1000);

    final next = ScreenCache(storage, now: () => time);
    await next.open('1');
    expect(next.contains('screen', url('/3')), isTrue);
    expect(next.contains('screen', url('/1')), isFalse);
    final updated = ScreenCache(storage, now: () => time);
    await updated.open('2');
    expect(updated.contains('screen', url('/3')), isFalse);
    expect(storage.files, hasLength(1));
  });

  test('files are read back', () async {
    final folder = await Directory.systemTemp.createTemp('cache');
    addTearDown(() => folder.delete(recursive: true));
    final files = FileCacheStorage(() async => Directory('${folder.path}/new'))
      ..write('a', [1])
      ..write('b', [2])
      ..write('a', [3]);
    expect(await files.read('a'), [3]);
    files
      ..delete(['never', 'a'])
      ..write('c', [])
      ..keepOnly({'b'});
    expect(await files.read('a'), isNull);
    expect(await files.read('c'), isNull);
    expect(await files.read('b'), [2]);
  });
}
