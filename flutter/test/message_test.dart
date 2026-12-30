import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/message.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  setUp(() {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home"><button label="Open" get="/sheet" open="sheet"/></screen>')
      ..on('GET /sheet', '<screen title="Sheet"><button label="Send" post="/send"/></screen>')
      ..on('GET /done', '<screen title="Done"/>');
  });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester) async {
    await pump(tester);
    await tap(tester, 'Open');
    await tap(tester, 'Send');
  }

  test('a message has text in any script, and maybe a tone', () {
    (String, MessageTone?)? parts(String? header) => switch (Message.parse(header)) {
      Message(:final text, :final tone) => (text, tone),
      null => null,
    };
    expect(parts('success Caf%C3%A9%20%F0%9F%8E%89%0A100%25+'), ('Café 🎉\n100%+', MessageTone.success));
    expect(parts('Invitation%20sent'), ('Invitation sent', null));
    expect(parts('success'), ('success', null));
    expect(parts('50% off'), ('50% off', null));
    expect(parts(null), isNull);
    expect(parts(' '), isNull);
  });

  testWidgets('a message shows after its sheet has closed and another screen has opened', (tester) async {
    server.on(
      'POST /send',
      '',
      status: 204,
      headers: {
        'nav-close': 'sheet',
        'nav-open': 'push /done',
        'nav-message': 'success Invitation%20sent',
      },
    );
    final semantics = tester.ensureSemantics();
    await send(tester);
    expect(find.text('Sheet'), findsNothing);
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(find.text('Invitation sent').hitTestable(), findsOneWidget);
    final live = tester.getSemantics(find.text('Invitation sent'));
    expect(live.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Invitation sent'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a refusal without markup shows its message in the sheet', (tester) async {
    server.on('POST /send', '', status: 409, headers: {'nav-message': 'danger Already%20invited'});
    await send(tester);
    expect(find.text('Sheet'), findsOneWidget);
    expect(find.text('Already invited').hitTestable(), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
  });

  testWidgets('navigation works on an error status', (tester) async {
    server.on('POST /send', '', status: 410, headers: {'nav-close': 'sheet', 'nav-open': 'push /done'});
    await send(tester);
    expect(find.text('Sheet'), findsNothing);
    expect(find.text('Done').hitTestable(), findsOneWidget);
  });

  testWidgets('a message goes along with a new app', (tester) async {
    server.on('POST /send', '<app href="/done"/>', headers: {'nav-message': 'Welcome'});
    await send(tester);
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(find.text('Welcome').hitTestable(), findsOneWidget);
  });

  testWidgets('a question can have a title, a message and a named button', (tester) async {
    server
      ..on('GET /home', '''
        <screen title="Home"><button label="Remove" post="/send"
          confirm-title="Remove Zoe?" confirm="She loses access." confirm-label="Yes"/></screen>''')
      ..on('POST /send', '', status: 204);
    await pump(tester);
    await tap(tester, 'Remove');
    expect(find.text('Remove Zoe?'), findsOneWidget);
    expect(find.text('She loses access.'), findsOneWidget);
    expect(server.requests, isNot(contains('POST /send')));
    await tap(tester, 'Yes');
    expect(server.requests, contains('POST /send'));
  });
}
