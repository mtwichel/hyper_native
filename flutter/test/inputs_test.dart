import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/ui/text_hints.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// Inputs as the user meets them.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> pump(WidgetTester tester, String inputs) async {
    server
      ..on('GET /', '<app href="/form"/>')
      ..on('GET /form', '''
        <screen title="Form">
          <form id="form" post="/send"><list>$inputs</list></form><button label="Send" submit="form"/>
        </screen>''')
      ..on('POST /send', '', status: 204);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('every input shows its error, and a toggle has it read aloud', (tester) async {
    final semantics = tester.ensureSemantics();
    const options = '<option value="a" label="A"/><option value="b" label="B"/>';
    await pump(tester, '''
      <text-field name="n" label="Name" error="No name"/>
      <toggle name="t" label="Terms" error="Accept them"/>
      <picker name="p" label="Menu" error="No menu">$options</picker>
      <picker name="q" label="Segments" style="segmented" error="No segment">$options</picker>
      <stepper name="s" label="Shots" error="Too few"/>
      <picker name="r" label="Inline" style="inline" error="No choice">$options</picker>''');
    for (final error in ['No name', 'Accept them', 'No menu', 'No segment', 'Too few', 'No choice']) {
      await tester.scrollUntilVisible(find.text(error), 50, scrollable: find.byType(Scrollable).first);
    }
    await tester.scrollUntilVisible(find.text('Accept them'), -50, scrollable: find.byType(Scrollable).first);
    expect(find.bySemanticsLabel(RegExp(r'Terms\nAccept them')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a text area grows, and sends its line breaks unchanged', (tester) async {
    await pump(tester, '<text-area name="notes" label="Notes" value="a&#10;b" min-lines="2" max-lines="4"/>');
    final field = tester.widget<TextField>(find.byType(TextField));
    expect((field.controller!.text, field.minLines, field.maxLines), ('a\nb', 2, 4));
    expect(field.keyboardType, TextInputType.multiline);
    await tester.enterText(find.byType(TextField), 'one\ntwo');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send notes=one%0Atwo');
  });

  testWidgets('a kind sets the keyboard, autofill and corrections, and an unknown one is text', (tester) async {
    await pump(tester, '''
      <text-field name="a" label="A" kind="code" max-length="4" autofocus="true"/>
      <text-field name="b" label="B" kind="username"/>
      <text-field name="c" label="C" kind="nope"/>
      <text-field name="d" label="D" kind="url" autocapitalize="words" autocorrect="on"/>''');
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(
      [for (final field in fields) (field.keyboardType, field.autofillHints?.single, field.textCapitalization, field.autocorrect)],
      [
        (TextInputType.number, 'oneTimeCode', TextCapitalization.none, false),
        (TextInputType.text, 'username', TextCapitalization.none, false),
        (TextInputType.text, null, TextCapitalization.sentences, true),
        (TextInputType.url, 'url', TextCapitalization.words, true),
      ],
    );
    // It has the focus already.
    tester.testTextInput.enterText('123456');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send a=1234&b=&c=&d=');
  });

  test('a maximum length', () {
    String cut(String text, {String old = ''}) => limited(text, limit: 3, old: old);
    expect(cut('abcd'), 'abc');
    expect(cut('xabc', old: 'abc'), 'abc');
    expect(cut('abcd', old: 'abcde'), 'abcd');
    expect(cut('ab\u{1F600}'), 'ab');
  });
}
