import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/phone.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// PhoneTests.swift, PhoneTest.kt and phone.test.ts have the same, with the same cases.
void main() {
  final cases = jsonDecode(File('../web/test/phone-cases.json').readAsStringSync()) as Map<String, dynamic>;
  List<List<String>> rows(String name) => [
    for (final row in cases[name] as List) (row as List).cast<String>(),
  ];

  test('a number is formatted for its country, and sent in one form', () {
    for (final [country, marked, looks, sent] in rows('typed')) {
      final text = marked.replaceFirst('|', '');
      final result = formatPhone(text, marked.indexOf('|'), country);
      expect('${result.text.substring(0, result.cursor)}|${result.text.substring(result.cursor)}', looks);
      expect(sentPhone(text, country), sent, reason: '$country $marked');
      expect(sentPhone(sent, country), sent);
    }
  });

  test('a number from the server looks as people in the country write it', () {
    for (final [country, value, looks] in rows('shown')) {
      expect(shownPhone(value, country), looks);
      expect(sentPhone(looks, country), value);
    }
  });

  test('no edit loses or moves a digit', () {
    var seed = 7;
    int random(int below) {
      seed = seed * 48271 % 2147483647;
      return seed % below;
    }

    const pieces = [
      '0',
      '1',
      '2',
      '5',
      '7',
      '9',
      '44',
      '+',
      '+1',
      ' ',
      '-',
      '(0)',
      'a',
      '555-0123',
      '\u0665',
    ];
    for (final country in ['US', 'GB', 'DE', 'BR', 'JP', 'AU', 'XX', '']) {
      var (text, cursor) = ('', 0);
      // What was typed, never formatted.
      var plain = '';
      for (var step = 0; step < 500; step++) {
        // Mostly at the cursor, as when typing fast.
        var start = random(4) > 0 ? cursor : random(text.length + 1);
        var end = start;
        if (random(3) == 0) {
          if (random(2) > 0) {
            start = max(0, start - 1);
          } else {
            end = min(text.length, start + random(6));
          }
        }
        final added = random(4) > 0 ? pieces[random(pieces.length)] : '';
        final from = phoneDigits(text.substring(0, start)).length;
        final to = phoneDigits(text.substring(0, end)).length;
        plain = phoneDigits(plain.substring(0, from) + added + plain.substring(to));
        final typed = text.substring(0, start) + added + text.substring(end);
        final result = formatPhone(typed, start + added.length, country);
        expect(phoneDigits(result.text), plain, reason: '$country $typed');
        expect(
          phoneDigits(result.text.substring(0, result.cursor)),
          phoneDigits(typed.substring(0, start + added.length)),
        );
        expect(formatPhone(result.text, result.cursor, country).text, result.text);
        (text, cursor) = plain.length > 18 ? ('', 0) : (result.text, result.cursor);
        if (text.isEmpty) plain = '';
      }
    }
  });

  late FakeServer server;
  Future<void> open(WidgetTester tester, String attributes) async {
    server = FakeServer()
      ..on('GET /', '<app href="/form"/>')
      ..on('GET /form', '''
        <screen title="Form">
          <form id="f" post="/send"><text-field name="p" kind="phone" $attributes/></form><button label="Send" submit="f"/>
        </screen>''')
      ..on('POST /send', '', status: 204);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  TextField field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField));

  testWidgets('a phone field has the keypad and the user\'s own number', (tester) async {
    await open(tester, 'country="US"');
    expect(field(tester).keyboardType, TextInputType.phone);
    expect(field(tester).autofillHints, [AutofillHints.telephoneNumber]);
  });

  testWidgets('typing fast, and editing in the middle', (tester) async {
    await open(tester, 'country="US" max-length="3"');
    await tester.showKeyboard(find.byType(TextField));
    TextEditingValue value() => field(tester).controller!.value;
    // What the keyboard sends for a change, with no frame after it.
    void change(int start, int end, String added) {
      final text = value().text.replaceRange(start, end, added);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: start + added.length),
        ),
      );
    }

    for (final key in '2125550123'.split('')) {
      change(value().text.length, value().text.length, key);
    }
    expect(value().text, '(212) 555-0123');
    change(7, 7, '9');
    expect((value().text, value().selection.start), ('(212) 595-50123', 8));
    change(7, 8, '');
    expect((value().text, value().selection.start), ('(212) 555-0123', 7));
    // Over what is between the digits.
    field(tester).controller!.selection = const TextSelection.collapsed(offset: 6);
    change(5, 6, '');
    expect((value().text, value().selection.start), ('(212) 555-0123', 4));
    change(4, 5, '');
    expect((value().text, value().selection.start), ('(212) 555-0123', 6));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send p=%2B12125550123');
    expect(value().text, '(212) 555-0123');
  });

  testWidgets('a number that is already there is sent in the same form', (tester) async {
    await open(tester, 'country="GB" value="020 7946 0958"');
    expect(field(tester).controller!.text, '020 7946 0958');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /send p=%2B442079460958');
  });
}
