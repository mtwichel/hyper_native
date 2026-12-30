import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

// Text, pictures and people.
void main() {
  late FakeServer server;

  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  Future<void> show(WidgetTester tester, String xml, {TextDirection direction = TextDirection.ltr}) async {
    server.on('GET /home', '<screen title="Home">$xml</screen>');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Directionality(textDirection: direction, child: child!),
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lines of text align as the nearest column does', (tester) async {
    await show(tester, '''
      <column align="center"><text>a</text><row><text>b</text></row>
        <column><text>c</text></column><column align="trailing"><text>d</text></column>
        <section><text>e</text></section></column>''');
    TextAlign? align(String text) => tester.widget<Text>(find.text(text)).textAlign;
    expect([for (final text in 'abcde'.split('')) align(text)], [
      TextAlign.center,
      TextAlign.center,
      TextAlign.start,
      TextAlign.end,
      TextAlign.start,
    ]);
  });

  const sentence = '''<text>
    By <b> continuing</b> you <i>really <b>do</b></i> accept the <link get="/terms">Ter<i>ms</i></link>
    or <link post="/no">not</link> &lt;b&gt;.
  </text>''';

  testWidgets('a sentence can have bold words and links in it', (tester) async {
    final semantics = tester.ensureSemantics();
    server.on('GET /terms', '<screen title="Conditions"/>');
    await show(tester, sentence);
    final text = tester.widget<RichText>(find.textContaining('By  continuing', findRichText: true));
    expect(text.text.toPlainText(), matches(RegExp(r'^By  continuing you really do accept the Terms\s+or not <b>\.$')));
    expect(find.semantics.byPredicate((node) => node.label == 'not' && node.flagsCollection.isLink), findsOne);
    await tester.tapOnText(find.textRange.ofSubstring('Ter'));
    await tester.pumpAndSettle();
    expect(find.text('Conditions'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('links in text can be reached with a keyboard, in order', (tester) async {
    server.on('POST /no', '', status: 204);
    server.on('GET /terms', '', status: 204);
    await show(tester, sentence);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /no');
  });
}
