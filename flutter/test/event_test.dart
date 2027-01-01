import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/src/core/element.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/hyper_event.dart';
import 'package:hyper_native/src/core/screen_cache.dart';

import 'fake_server.dart';

/// The same as EventTests.swift and EventTest.kt, in the same order.
void main() {
  late FakeServer server;
  late MemoryStorage storage;
  late List<HyperEvent> events;
  late HyperApp app;

  HyperApp newApp() => HyperApp(
    cache: ScreenCache(storage),
    home: Uri.parse('http://shop.test/'),
    transport: server,
    inputs: {'text-field': (_) => ''},
    catalogs: ['core/1'],
    copy: (_) async => true,
    onEvent: (event) => events.add(event),
  );

  /// What happened since the last time, as short lines.
  Future<List<String>> told() async {
    await pumpEventQueue();
    final lines = [for (final event in events) '$event'.replaceFirst('http://shop.test', '')];
    events.clear();
    return lines;
  }

  Element find(String id) => app.visibleScreen!.content!.first((element) => element.id == id)!;
  Future<void> tap(String id) => app.tap(find(id), app.visibleScreen!);

  setUp(() async {
    storage = MemoryStorage();
    events = [];
    server = FakeServer()
      ..on(
        'GET /',
        '<app><tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/></app>',
      )
      ..on('GET /home', '''
        <screen title="Home">
          <button id="open" get="/item?from=home" open="push"/>
          <form id="find" get="/results" open="push"><text-field name="q"/><button id="go" submit=""/></form>
          <form id="save" post="/save"><text-field name="secret"/></form>
          <button id="send" submit="save"/>
          <button id="copy" copy="K7"/>
          <button id="lost" get="/lost" open="push"/>
          <button id="again" get="/item" open="replace"/>
          <button id="live" get="/live" target="this" trigger="every 5s"/>
          <countdown id="over" seconds="0" get="/over" target="this"/>
        </screen>''')
      ..on('GET /item?from=home', '<screen title="Item"><button id="done" close="screen"/></screen>')
      ..on('GET /item', '<screen title="Item"/>')
      ..on('GET /results?q=hush', '<screen title="Results"/>')
      ..on('GET /more', '<screen title="More"/>')
      ..on('POST /save', '', status: 204);
    app = newApp();
    await app.start();
  });

  test('a screen is told about when it shows, also by going back and in another tab', () async {
    expect(await told(), ['screen /home 200']);
    await tap('open');
    expect(await told(), ['control GET /item open', 'screen /item 200']);
    await app.setPath([], app.baseLayer!);
    expect(await told(), ['screen /home 200']);
    await app.select('more');
    await app.select('home');
    expect(await told(), ['screen /more 200', 'screen /home 200']);
    await app.load(app.visibleScreen!);
    expect(await told(), isEmpty);
    await tap('again');
    expect(await told(), ['control GET /item again', 'screen /item 200']);
  });

  test('a control is told about when the user used it', () async {
    await told();
    await tap('copy');
    await tap('send');
    expect(await told(), ['control /home copy', 'control POST /save send']);
    await app.poll(find('live'), app.visibleScreen!);
    expect(await told(), ['failure GET /live 404']);
    await app.runDue(app.visibleScreen!);
    expect(await told(), ['failure GET /over 404']);
    await tap('open');
    await told();
    await tap('done');
    expect(await told(), ['control /item done', 'screen /home 200']);
  });

  test('values of forms are left out', () async {
    await told();
    app.enter('hush', find('find').first((element) => element.tag == 'text-field')!, app.visibleScreen!);
    await tap('go');
    expect(server.requests.last, 'GET /results?q=hush');
    expect(await told(), ['control GET /results go', 'screen /results 200']);
    await app.setPath([], app.baseLayer!);
    server.on('GET /results?q=hush', '', status: 500);
    await tap('go');
    expect(await told(), ['screen /home 200', 'control GET /results go', 'failure GET /results 500']);
  });

  test('a failed request is told about, with its status if it got one', () async {
    await told();
    server.on('POST /save', '', status: 503);
    await tap('send');
    expect(await told(), ['control POST /save send', 'failure POST /save 503']);
    server.isDown = true;
    await tap('send');
    expect(await told(), ['control POST /save send', 'failure POST /save']);
    server.isDown = false;
    server.on('POST /save', '<oops');
    await tap('send');
    expect(await told(), ['control POST /save send', 'failure /save 200']);
    await tap('lost');
    expect(await told(), ['control GET /lost lost', 'failure GET /lost 404']);
  });

  // Not on the web, where the browser keeps the copies.

  test('a copy is told about without a status', () async {
    const headers = {'cache-control': 'max-age=60'};
    server
      ..on('GET /', '<app href="/home"/>', headers: headers)
      ..on('GET /home', '<screen title="Home"/>', headers: headers);
    app = newApp();
    await app.start();
    await told();
    app = newApp();
    await app.start();
    expect(await told(), ['screen /home']);
  });
}
