import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same rules as selection.test.ts, SelectionTests.swift and SelectionTest.kt.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  testWidgets('what is selected looks and sounds so, and an update changes it', (tester) async {
    final semantics = tester.ensureSemantics();
    server
      ..on(
        'GET /home',
        '''
        <screen><chip id="a" selected="true" icon="home" put="/x">A</chip><card id="b" selected="false" put="/x"><text>B</text></card>
        <item id="c" title="C" selected="true" put="/x"/><item title="D" put="/x"/>
        <card id="e" selected="true" put="/x"><text>E</text><button label="Inside" put="/x"/></card><button label="Flip" post="/flip"/></screen>''',
      )
      ..on('POST /flip', '''
        <response><update target="#a" selected="false"/><update target="#b" selected="true"/>
        <update target="#c" selected="false"/><update target="#e" selected="false"/></response>''');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
    List<Tristate> selected() => [
      for (final label in ['A', 'B', 'C', 'D', 'E'])
        tester.getSemantics(find.text(label)).getSemanticsData().flagsCollection.isSelected,
    ];
    const yes = Tristate.isTrue, no = Tristate.isFalse, none = Tristate.none;
    expect(selected(), [yes, no, yes, none, yes]);
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    await tester.tap(find.text('Flip'));
    await tester.pumpAndSettle();
    expect(selected(), [no, yes, no, none, no]);
    expect(find.byIcon(Icons.check), findsNWidgets(1));
    semantics.dispose();
  });
}
