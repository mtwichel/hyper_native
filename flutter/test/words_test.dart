import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// WordsTests.swift, WordsTest.kt and words.test.ts have the same.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  final german = HyperWords(
    unreachable: 'Der Server ist nicht erreichbar.',
    cancel: 'Abbrechen',
    discard: 'Verwerfen',
    clearSearch: 'Suche leeren',
    increase: (label) => '$label erhöhen',
  );

  /// Draws the app, or the same one again with other words.
  Future<void> pump(WidgetTester tester, HyperWords words) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(),
          transport: server,
          words: words,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  const save = '<screen title="Home"><button label="Save" post="/save"/></screen>';

  testWidgets('a message for an unreachable server is the one of the app', (tester) async {
    server.on('GET /home', save);
    await pump(tester, german);
    server.isDown = true;
    await tap(tester, 'Save');
    expect(find.text('Der Server ist nicht erreichbar.'), findsOne);
  });

  testWidgets('what the app leaves out is English', (tester) async {
    server.on('GET /home', save);
    await pump(tester, german);
    await tap(tester, 'Save');
    expect(find.text('Something went wrong. Please try again.'), findsOne);
  });

  testWidgets('the buttons of a question are those of the app', (tester) async {
    server
      ..on('GET /home', '<screen title="Home"><button label="Change" get="/edit" open="sheet"/></screen>')
      ..on(
        'GET /edit',
        '''
        <screen title="Edit"><form post="/save" guard="Discard changes?"><text-field name="a" label="Name"/></form></screen>''',
      );
    await pump(tester, german);
    await tap(tester, 'Change');
    await tester.enterText(find.byType(TextField), 'Ada');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOne);
    await tap(tester, 'Abbrechen');
    expect(find.text('Edit'), findsOne);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'Verwerfen');
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('a label that is only read aloud is the one of the app', (tester) async {
    server.on('GET /home', '<screen title="Home"><stepper name="cups" label="Tassen"/></screen>');
    await pump(tester, german);
    expect(find.byTooltip('Tassen erhöhen'), findsOne);
    expect(find.byTooltip('Decrease Tassen'), findsOne);
  });

  testWidgets('new words show without losing what was typed', (tester) async {
    server.on('GET /home', '''
      <screen title="Home"><search name="q"/><text-field name="a" label="Name"/>
      <stepper name="cups" label="Tassen"/><button label="Save" post="/save"/></screen>''');
    await pump(tester, const HyperWords());
    await tester.enterText(find.byType(TextField).first, 'Tee');
    await tester.enterText(find.byType(TextField).last, 'Ada');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search'), findsOne);
    await pump(tester, german);
    expect(find.byTooltip('Suche leeren'), findsOne);
    expect(find.byTooltip('Tassen erhöhen'), findsOne);
    expect(find.text('Tee'), findsOne);
    expect(find.text('Ada'), findsOne);
    server.isDown = true;
    await tap(tester, 'Save');
    expect(find.text('Der Server ist nicht erreichbar.'), findsOne);
  });
}
