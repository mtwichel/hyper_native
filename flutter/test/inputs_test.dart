import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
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
}
