import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/overlays.dart';
import 'package:hyper_native/src/ui/overlays.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// What is on top of an image. OverlayTests.swift, OverlaysTest.kt and overlays.test.ts have the same.
void main() {
  Element image(String xml, [String attributes = '']) =>
      Element.parse(utf8.encode("<image src='/a.png' $attributes>$xml</image>"));

  test('a badge is in the corner it names', () {
    final element = image(
      "<badge>a</badge><badge corner='top-leading'>b</badge>"
      "<slot id='s'><badge corner='top-leading'>c</badge></slot><badge corner='middle'>d</badge>",
    );
    expect(
      [
        for (final corner in corners) [for (final badge in badgesIn(corner, element)) badge.text],
      ],
      [
        ['b', 'c'],
        <String>[],
        <String>[],
        ['a', 'd'],
      ],
    );
  });

  test('a progress bar needs a value and a lower edge', () {
    expect(progressValueOf(progressBarOf(image("<progress/><progress value='1.5'/>"))!), 1);
    expect(progressBarOf(image('<progress/>')), isNull);
    expect(progressBarOf(image("<progress value='0.5'/>", "shape='circle'")), isNull);
  });

  test('all of it is read as one thing', () {
    const overlays = "<badge>12:34</badge><progress value='0.404'/>";
    expect(pictureLabelOf(image(overlays, "label='Lisbon'")), 'Lisbon, 12:34, 40%');
    expect(pictureLabelOf(image(overlays)), '12:34, 40%');
    expect(pictureLabelOf(image('', "label='Lisbon'")), 'Lisbon');
    expect(pictureLabelOf(image('')), isNull);
  });

  test('text on a tone can be read', () {
    final grays = [for (var i = 0; i < 256; i++) Color.fromARGB(255, i, i, i)];
    for (final color in [...grays, ...Colors.primaries]) {
      final (text, behind) = (contrastOf(color).computeLuminance(), color.computeLuminance());
      final (light, dark) = text > behind ? (text, behind) : (behind, text);
      expect((light + 0.05) / (dark + 0.05), greaterThanOrEqualTo(4.5), reason: '$color');
    }
  });

  testWidgets('they are on the picture, and are read and tapped with it', (tester) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('POST /open', '', status: 204)
      ..on(
        'GET /home',
        '''<screen title="Home"><image label="A" ratio="2" post="/open">
        <badge corner="top-leading">New</badge><badge>${'12:34 ' * 40}</badge><progress value="0.4"/></image></screen>''',
      );
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => Directionality(textDirection: direction, child: child!),
          home: HyperView(
            key: ValueKey(direction),
            url: Uri.parse('http://shop.test/'),
            registry: Registry(),
            transport: server,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final picture = tester.getRect(find.byType(AspectRatio));
      final badge = tester.getRect(find.widgetWithText(BadgeView, 'New'));
      expect(badge.top, picture.top + 8);
      direction == TextDirection.ltr
          ? expect(badge.left, picture.left + 8)
          : expect(badge.right, picture.right - 8);
      final bar = tester.getRect(find.byType(ProgressComponent));
      expect((bar.bottom, bar.width), (picture.bottom, picture.width));
      expect(find.bySemanticsLabel(RegExp('^A, New, 12:34 .*, 40%\$')), findsOneWidget);
      await tester.tap(find.text('New'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(server.requests.last, 'POST /open');
      server.requests.clear();
    }
  });
}
