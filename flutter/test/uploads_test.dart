import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:hyper_native/src/core/uploads.dart';

import 'fake_server.dart';

String form([String field = '']) =>
    '''
  <screen title="Home"><button id="cancel" close="sheet"/><form id="f" post="/send"><text-field id="note" name="note" value="hi"/>
  <file-field id="photo" name="photo" upload="/uploads" $field/></form><button id="send" submit="f"/></screen>''';
const answer = '''
  <upload url="https://storage.test/8f2?s=1" ref="photos/8f2"><header name="X-Kind" value="photo"/>
  <header name="authorization" value="Bearer secret"/><header name="Cookie" value="a=1"/></upload>''';

/// The same rules as uploads.test.ts, UploadTests.swift and UploadTest.kt.
void main() {
  late FakeServer server;
  late HyperApp app;
  late List<Upload> uploads;
  late int status;
  late Future<void> Function() during;
  setUp(() {
    server = FakeServer();
    (uploads, status, during) = ([], 200, () async {});
  });

  final file = PickedFile(name: 'a.png', type: 'image/png', size: 3, read: () async => utf8.encode('abc'));
  Screen visible() => app.visibleScreen!;
  Element element(String id) => visible().content!.first((each) => each.id == id)!;
  Future<void> tap(String id) => app.tap(element(id), visible());
  void pick() => app.pick(file, element('photo'), visible());

  Future<void> start([String? home]) async {
    server
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', home ?? form())
      ..on('POST /uploads', answer)
      ..on('POST /send', '', status: 204);
    app = HyperApp(
      cache: ScreenCache(MemoryStorage()),
      home: Uri.parse('https://shop.test/'),
      transport: server,
      inputs: Registry().inputs,
      catalogs: ['core/1'],
      token: (_) => 'secret',
      uploader: (upload, _, onProgress) async {
        uploads.add(upload);
        onProgress(0.5);
        expect(visible().progress[element('photo').uid], 0.5);
        await during();
        return status;
      },
    );
    await app.start();
  }

  const asked = 'POST /uploads name=a.png&type=image%2Fpng&size=3';
  const sent = 'POST /send note=hi&photo=photos%2F8f2';
  const failure = 'The file could not be uploaded. Please try again.';

  test('a file goes to the storage service, and the form gets its name there', () async {
    await start();
    pick();
    await tap('send');
    expect(server.requests.skip(2), [asked, sent]);
    expect(server.tokens.last, 'Bearer secret');
    expect('${uploads.single.url}', 'https://storage.test/8f2?s=1');
    expect(visible().progress, isEmpty);
  });

  test('the storage service never gets a cookie or a token', () async {
    await start();
    pick();
    await tap('send');
    expect(uploads.single.headers, {'X-Kind': 'photo', 'Content-Type': 'image/png'});
  });

  test('a failed upload keeps the form, and can be tried again', () async {
    await start();
    pick();
    status = 403;
    await tap('send');
    expect(visible().errorMessage, failure);
    expect(server.requests.last, asked);
    expect(app.value(element('photo'), visible()), 'a.png');
    status = 200;
    server.on('POST /send', form('error="Blurred"'), status: 422);
    await tap('send');
    expect(uploads, hasLength(2));
    // The file has arrived, whatever is wrong with the form.
    server.on('POST /send', '', status: 204);
    await tap('send');
    expect(uploads, hasLength(2));
    expect(server.requests.last, sent);
    // Once it is saved, the name may no longer be good.
    await tap('send');
    expect(uploads, hasLength(3));
  });

  test('the server can refuse an upload, with the form', () async {
    await start();
    server.on('POST /uploads', form('error="Too many"'), status: 422);
    pick();
    await tap('send');
    expect(element('photo')['error'], 'Too many');
    expect(visible().files, hasLength(1));
    expect(uploads, isEmpty);
    expect(server.requests.last, asked);
  });

  test('an upload that is not secure is refused', () async {
    await start();
    server.on('POST /uploads', '<upload url="http://storage.test/8f2" ref="8f2"/>');
    pick();
    await tap('send');
    expect(uploads, isEmpty);
    expect(visible().errorMessage, failure);
  });

  test('nothing is sent if the screen closes during the upload, or for no file', () async {
    await start('<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>');
    server.on('GET /edit', form());
    await tap('edit');
    await tap('send');
    expect(server.requests.last, 'POST /send note=hi');
    pick();
    during = () => tap('cancel');
    await tap('send');
    expect(server.requests.last, asked);
  });

  test('the request itself has the file, and no cookies', () async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    final got = <Object?>[];
    http.listen((request) async {
      got.addAll([request.method, await utf8.decodeStream(request)]);
      got.addAll([request.headers.value('cookie'), request.headers.value('authorization')]);
      request.headers.forEach((name, _) => name.startsWith('hyper-') ? got.add(name) : null);
      request.response.statusCode = 201;
      await request.response.close();
    });
    final url = Uri.parse('http://127.0.0.1:${http.port}/8f2');
    expect(await uploadFile((url: url, headers: {'X-Kind': 'photo'}, reference: ''), file, (_) {}), 201);
    expect(got, ['PUT', 'abc', null, null]);
  });
}
