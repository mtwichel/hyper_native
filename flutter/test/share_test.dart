import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  testWidgets('sharing and copying need no request', (tester) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '''
        <screen title="Home">
          <toolbar><button placement="secondary" label="Copy code" copy="K7"/></toolbar>
          <item title="Share it" share="https://a.test/7"/>
          <button label="Copy it" copy="Zoë"/>
        </screen>''');
    final calls = <(String, Object?)>[];
    var canShare = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Share.invoke' && !canShare) throw MissingPluginException();
      if (call.method == 'Share.invoke') calls.add(('share', call.arguments));
      if (call.method == 'Clipboard.setData') calls.add(('copy', (call.arguments as Map)['text']));
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(String text) async {
      await tester.tap(find.text(text).hitTestable());
      await tester.pumpAndSettle();
    }

    await tap('Share it');
    expect(calls, [('share', 'https://a.test/7')]);
    expect(find.text('Copied'), findsNothing);

    await tap('Copy it');
    expect(calls.last, ('copy', 'Zoë'));
    expect(find.text('Copied').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tap('Copy code');
    expect(calls.last, ('copy', 'K7'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    canShare = false;
    await tap('Share it');
    expect(calls.last, ('copy', 'https://a.test/7'));
    expect(find.text('Copied').hitTestable(), findsOneWidget);
    expect(server.requests, ['GET /', 'GET /home']);
  });

  testWidgets('a link, card, banner and chip can copy too', (tester) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '''
        <screen title="Home">
          <text><link copy="link">In text</link></text>
          <card copy="card"><text>In card</text></card>
          <banner title="In banner" copy="banner"/>
          <chip copy="chip">In chip</chip>
        </screen>''');
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text']);
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('In text'));
    for (final text in ['In card', 'In banner', 'In chip']) {
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
    }
    await tester.pumpAndSettle();
    expect(copied, ['link', 'card', 'banner', 'chip']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
