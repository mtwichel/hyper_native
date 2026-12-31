import 'dart:convert';
import 'dart:ui' show Tristate, CheckedState;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/options.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same rules as choices.test.ts, ChoicesTests.swift and ChoicesTest.kt.
void main() {
  late FakeServer server;
  setUp(
    () => server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('POST /do', '', status: 204),
  );

  Element parse(String xml) => Element.parse(utf8.encode(xml));
  Future<void> show(WidgetTester tester, String content) async {
    server.on('GET /home', '<screen>$content</screen>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    server.requests.clear();
  }

  const options =
      '<option value="a"/><option value="b"/><option value="c"/><option value="off" disabled="true"/>';

  test('a tap on an option chooses it, unless it is disabled or there are enough', () {
    final one = parse('<picker>$options</picker>');
    expect(
      [
        for (final each in ['b', 'a', 'off']) one.toggling(each, 'a'),
      ],
      ['b', null, null],
    );
    final many = parse('<multi-picker max="2">$options</multi-picker>');
    expect(many.toggling('b', 'a'), 'a\nb');
    expect(many.toggling('a', 'a\nb'), 'b');
    expect(many.toggling('c', 'a\nb'), null);
    expect(
      [
        for (final each in ['a', 'c', 'off']) many.allows(each, 'a\noff'),
      ],
      [true, false, false],
    );
    final search = parse(
      '<text-field><option value="Lisbon"/><option value="Lima" disabled="true"/></text-field>',
    );
    expect(search.suggestions('li').map((option) => option.value), ['Lisbon']);
  });

  testWidgets('chips and cards are sent with their form, and start at the first option that can be chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, '''
      <form id="f" post="/do"><picker name="milk" style="chips"><option value="no" label="None" disabled="true"/><option value="oat" label="Oat"/>
      <option value="soy" label="Soy"/></picker><multi-picker id="m" name="extra" style="cards" max="2" value="gone"><option value="a" label="A" detail="+1" icon="add"/>
      <option value="b" label="B"/><option value="c" label="C"/><option value="gone" label="Gone" disabled="true"/></multi-picker>
      <button id="go" submit="true"/></form>''');
    CheckedState checked(String label) => tester
        .getSemantics(find.bySemanticsLabel(RegExp('^$label')))
        .getSemanticsData()
        .flagsCollection
        .isChecked;
    Tristate enabled(String label) => tester
        .getSemantics(find.bySemanticsLabel(RegExp('^$label')))
        .getSemanticsData()
        .flagsCollection
        .isEnabled;
    const labels = ['None', 'Oat', 'Soy', 'A', 'B', 'C', 'Gone'];
    const yes = CheckedState.isTrue, no = CheckedState.isFalse;
    expect(labels.map(checked), [no, yes, no, no, no, no, yes]);
    await tester.tap(find.text('Soy'));
    await tester.tap(find.text('None'));
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(labels.map(checked), [no, no, yes, yes, no, no, yes]);
    expect(labels.map(enabled), [
      Tristate.isFalse, Tristate.isTrue, Tristate.isTrue, Tristate.isTrue, //
      Tristate.isFalse, Tristate.isFalse, Tristate.isFalse,
    ]);
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /do milk=soy&extra=gone&extra=b']);
    semantics.dispose();
  });

  testWidgets('they are one group for the keyboard, and send each change', (tester) async {
    await show(tester, '''
      <picker name="size" label="Size" value="s" style="cards" put="/size"><option value="s" label="Small" detail="8 oz" icon="bag"/>
      <option value="m" label="Medium"/><option value="l" label="Large" disabled="true"/></picker>''');
    server.on('PUT /size', '', status: 204);
    expect(find.text('8 oz'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    for (var i = 0; i < 5 && server.requests.isEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(server.requests, ['PUT /size size=m']);
  });

  testWidgets('the other styles show what they can of an option', (tester) async {
    const extras =
        '<option value="s" label="Small" detail="8 oz" icon="bag"/><option value="m" label="Medium" disabled="true"/>';
    await show(tester, '''
      <picker name="b" label="B" style="segmented">$extras</picker><picker name="c" label="C" style="inline">$extras</picker>
      <picker name="a" label="Menu">$extras</picker>''');
    expect(find.text('8 oz'), findsOneWidget);
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('8 oz'), findsNWidgets(2));
    final items = tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>));
    expect(items.map((item) => item.enabled), [true, false]);
  });
}
