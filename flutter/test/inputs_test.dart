import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/local_date.dart';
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

  testWidgets('a kind sets the keyboard, autofill and corrections, and an unknown one is text', (
    tester,
  ) async {
    await pump(tester, '''
      <text-field name="a" label="A" kind="code" max-length="4" autofocus="true"/>
      <text-field name="b" label="B" kind="username"/>
      <text-field name="c" label="C" kind="nope"/>
      <text-field name="d" label="D" kind="url" autocapitalize="words" autocorrect="on"/>''');
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(
      [
        for (final field in fields)
          (field.keyboardType, field.autofillHints?.single, field.textCapitalization, field.autocorrect),
      ],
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

  testWidgets('a date field asks for the date, then the time, and saves itself', (tester) async {
    tester.platformDispatcher
      ..localesTestValue = const [Locale('de')]
      ..alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    server.on('PUT /when', '', status: 204);
    await pump(tester, '''
      <date-field name="when" label="Pick up" kind="datetime" value="2027-01-10T18:00"
        min="2027-01-05T08:00" max="2027-01-20T17:00" put="/when"/>
      <date-field name="day" label="Day" clearable="true" value="2027-03-01"/>''');
    // Not "Mar", as in English.
    expect(find.textContaining('März'), findsOneWidget);
    await tester.tap(find.text('Pick up'));
    await tester.pumpAndSettle();
    expect(find.text('Abbrechen'), findsOneWidget);
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // The time was too late for the last day.
    expect(server.requests.last, 'PUT /when when=2027-01-20T17%3A00');
    await tester.tap(find.byTooltip('Clear Day'));
    await tester.pumpAndSettle();
    expect(find.text('Choose'), findsOneWidget);
  });

  test('local dates and times', () {
    expect(DateKind.date.format(DateKind.date.parse('2028-02-29')!), '2028-02-29');
    expect(DateKind.time.format(DateKind.time.parse('08:05:30')!), '08:05');
    expect(DateKind.datetime.format(DateKind.datetime.parse('2027-01-10T18:00')!), '2027-01-10T18:00');
    for (final text in ['2027-02-30', '10/01/2027', '', '2027-01-10T18:00', null]) {
      expect(DateKind.date.parse(text), isNull);
    }
    expect(DateKind.time.parse('24:00'), isNull);
    expect(DateKind.of('nope'), DateKind.date);
  });

  testWidgets('a text field suggests its own options, and takes something else too', (tester) async {
    await pump(tester, '''
      <text-field name="roast" label="Roast">
        <option value="light" label="Light roast"/><option value="dark" label="Dark roast"/>
      </text-field>''');
    await tester.enterText(find.byType(TextField), 'DARK');
    await tester.pumpAndSettle();
    expect(find.text('Light roast'), findsNothing);
    await tester.tap(find.text('Dark roast'));
    await tester.pumpAndSettle();
    expect(find.text('dark'), findsOneWidget);
    expect(find.text('Dark roast'), findsNothing);
    await tester.enterText(find.byType(TextField), 'burnt');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send roast=burnt');
  });

  testWidgets('suggestions from the server are chosen with the keyboard, without another request', (
    tester,
  ) async {
    server
      ..on('GET /cities?city=par', '<response><option value="Paris" label="Paris, France"/></response>')
      ..on('GET /cities?city=parx', '<response/>');
    await pump(tester, '<text-field name="city" label="City" get="/cities" target="this" swap="inner"/>');
    await tester.enterText(find.byType(TextField), 'par');
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('Paris, France'), findsOneWidget);
    final count = server.requests.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('Paris'), findsOneWidget);
    expect(find.text('Paris, France'), findsNothing);
    expect(server.requests.length, count);
    await tester.enterText(find.byType(TextField), 'parx');
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('Paris, France'), findsNothing);
  });

  testWidgets('a multi-picker sends repeated fields, above the keyboard', (tester) async {
    await pump(tester, '''
      <multi-picker name="x" label="Extras" value="oat" search="true" custom="true" max="3">
        <option value="oat" label="Oat milk"/><option value="soy" label="Soy milk"/><option value="ice" label="Ice"/>
      </multi-picker>''');
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(find.byType(TextField), 'SOY');
    await tester.pumpAndSettle();
    expect(find.text('Ice'), findsNothing);
    await tester.tap(find.text('Soy milk').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Sugar ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final ice = tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Ice'));
    expect(ice.onChanged, isNull);
    tester.view.resetViewInsets();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Oat milk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send x=soy&x=Sugar');
  });
}
