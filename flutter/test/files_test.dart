import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/files.dart';
import 'package:hyper_native/src/core/hyper_app.dart';
import 'package:hyper_native/src/core/navigation.dart';
import 'package:hyper_native/src/core/screen_cache.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// Remembers bodies with files too, with "B" for the boundary.
class FileServer implements Transport {
  final server = FakeServer();
  String last = '';
  Future<void> Function(Request)? during;

  @override
  Future<Response> send(Request request) async {
    final bytes = request.bytes;
    last = (bytes == null ? request.body ?? '' : utf8.decode(bytes)).replaceAll(
      RegExp('hyper-[0-9a-f]{32}'),
      'B',
    );
    if (bytes != null) await during?.call(request);
    return server.send(request);
  }
}

String form([String attributes = '', String field = '']) =>
    '''
  <screen title="Home"><form id="f" post="/send" $attributes><text-field id="note" name="note" value="hi"/>
  <multi-picker name="tag" value="a&#10;b"/><file-field id="photo" name="photo" max-size="2500000" $field/></form>
  <button id="send" submit="f" label="Send"/></screen>''';

final texts = [
  for (final (name, value) in [('note', 'hi'), ('tag', 'a'), ('tag', 'b')])
    '--B\r\nContent-Disposition: form-data; name="$name"\r\n\r\n$value\r\n',
].join();
const photo =
    '--B\r\nContent-Disposition: form-data; name="photo"; filename="%22a.png"\r\nContent-Type: image/png\r\n\r\nabc\r\n';

PickedFile file({String name = 'a.png', int size = 3}) =>
    PickedFile(name: name, type: 'image/png', size: size, read: () async => utf8.encode('abc'));

/// The same rules as files.test.ts, FileTests.swift and FileTest.kt.
void main() {
  late FileServer server;
  late HyperApp app;
  setUp(() => server = FileServer());

  Future<void> start(String screen) async {
    server.server
      ..on('GET /', '<app href="/form"/>')
      ..on('GET /form', screen);
    app = HyperApp(
      cache: ScreenCache(MemoryStorage()),
      home: Uri.parse('http://shop.test/'),
      transport: server,
      inputs: Registry().inputs,
      catalogs: ['core/1'],
    );
    await app.start();
  }

  Screen visible() => app.visibleScreen!;
  Element element(String id) => visible().content!.first((each) => each.id == id)!;
  Future<void> send() => app.tap(element('send'), visible());
  void pick(PickedFile? file) => app.pick(file, element('photo'), visible());
  Future<void> wait() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('a form with a file input is sent as multipart', () async {
    await start(form());
    server.server.on('POST /send', '', status: 204);
    await send();
    expect(server.last, '$texts--B--\r\n');
    pick(file(name: '"a.png'));
    expect(app.value(element('photo'), visible()), '"a.png');
    final progress = <double?>[];
    server.during = (request) async {
      request.onProgress!(0.5);
      progress.add(visible().progress[element('photo').uid]);
    };
    await send();
    expect(server.last, '$texts$photo--B--\r\n');
    expect(progress, [0.5]);
    expect(visible().progress, isEmpty);
  });

  test('a file that is too large is refused, with a message', () async {
    await start(form());
    pick(file(size: 2500001));
    expect(visible().errorMessage, 'That file is too large. Choose one of at most 2.5 MB.');
    expect(visible().files, isEmpty);
    pick(file(size: 2500000));
    expect(visible().files, hasLength(1));
    expect([5000000, 1500, 12].map(sizeText), ['5 MB', '1.5 KB', '12 bytes']);
  });

  test('a 413 has a message of its own, and keeps the form', () async {
    await start(form());
    server.server.on('POST /send', '', status: 413);
    pick(file());
    await send();
    expect(visible().errorMessage, 'That is too large to send.');
    expect(visible().files, hasLength(1));
  });

  test('a file stays chosen after an error and a refresh, but is never saved', () async {
    await start(form());
    server.server.on('POST /send', form('', 'error="Blurred"'), status: 422);
    pick(file());
    await send();
    expect(element('photo')['error'], 'Blurred');
    expect(app.value(element('photo'), visible()), 'a.png');
    await app.load(visible());
    expect(visible().files, hasLength(1));
    app.enter('newer', element('note'), visible());
    expect(app.save(), allOf(contains('newer'), isNot(contains('a.png'))));
    server.server.on('POST /send', form());
    await send();
    expect(visible().files, isEmpty);
  });

  test('asking while the form is filled in sends only the name', () async {
    await start(form('trigger="change"'));
    server.server.on('POST /send', '', status: 204);
    pick(file());
    await wait();
    expect(server.last, 'note=hi&tag=a&tag=b&photo=a.png');
  });

  test('an input can save its file by itself', () async {
    await start('<screen><file-field id="photo" name="photo" post="/photo"/></screen>');
    server.server.on('POST /photo', '', status: 204);
    pick(file(name: '"a.png'));
    await wait();
    expect(server.last, '$photo--B--\r\n');
  });

  test('choosing a file asks before it is lost, and taking it away does not', () async {
    await start(form('guard="Sure?"'));
    pick(file());
    expect(app.guardQuestion([visible()]), 'Sure?');
    pick(null);
    expect(app.guardQuestion([visible()]), isNull);
  });

  testWidgets('the input asks the app for a file, and shows it', (tester) async {
    final asked = <Object>[];
    server.server
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', form('', 'label="Photo" accept="image/*, .pdf"'));
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(),
          transport: server,
          pickFile: (source, accept) async {
            asked.addAll([source, accept]);
            return file();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photo library'));
    await tester.pumpAndSettle();
    expect(asked, [
      FileSource.photos,
      ['image/*', '.pdf'],
    ]);
    expect(find.text('a.png'), findsOneWidget);
    final answer = Completer<void>();
    server.during = (request) {
      request.onProgress!(0.5);
      return answer.future;
    };
    server.server.on('POST /send', '', status: 204);
    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);
    answer.complete();
    await tester.pumpAndSettle();
    expect(server.last, contains('filename="a.png"'));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.byTooltip('Remove file'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a file'), findsOneWidget);
  });
}
