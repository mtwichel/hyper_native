import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  late FakeServer server;

  Future<void> pump(WidgetTester tester, String content, {bool settles = true}) async {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>')
      ..on('GET /zoe', '<screen title="About Zoe"/>')
      ..on('POST /follow', '', status: 204);
    final registry = Registry(catalog: 'test/1')
      ..component(
        'face',
        (context, node) => SizedBox.square(dimension: 20, child: Text(node.string('of') ?? '')),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    // A spinner never does.
    for (var i = 0; !settles && i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (settles) await tester.pumpAndSettle();
    server.requests.clear();
  }

  testWidgets('rows with slots align with those that use icon or detail', (tester) async {
    await pump(tester, '''
      <list>
        <item title="With icon" icon="home" detail="one"/>
        <item title="With slots"><leading><face of="Z"/></leading><trailing><text>two</text></trailing></item>
        <item title="With a button" icon="home"><trailing><button label="Go" post="/follow"/></trailing></item>
      </list>''');
    expect(tester.getTopLeft(find.text('With slots')).dx, tester.getTopLeft(find.text('With icon')).dx);
    expect(tester.getTopRight(find.text('two')).dx, tester.getTopRight(find.text('one')).dx);
    double height(String title) =>
        tester.getSize(find.ancestor(of: find.text(title), matching: find.byType(Row)).first).height;
    expect(height('With a button'), 56);
  });

  testWidgets('a control in a slot works on its own', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, '''
      <list><item title="Zoe" subtitle="Nearby" get="/zoe">
        <trailing><button label="Follow" post="/follow"/></trailing>
      </item></list>''');
    expect(tester.getSemantics(find.text('Zoe')).label, 'Zoe\nNearby');
    expect(tester.getSemantics(find.text('Follow')).label, 'Follow');
    await tester.tap(find.text('Follow'));
    await tester.pumpAndSettle();
    expect(server.requests, ['POST /follow']);
    await tester.tap(find.text('Zoe'));
    await tester.pumpAndSettle();
    expect(find.text('About Zoe'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets("an item has a row's padding only in a list", (tester) async {
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    await pump(tester, '<item title="Bare"/><text>Beside</text>');
    expect(left('Bare'), left('Beside'));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, '''
      <column padding="16">
        <card><item title="Default" get="/zoe"/><text>Text</text></card>
        <card padding="0"><item title="None"/></card>
      </column>''');
    expect(left('Default'), left('Text'));
    expect(left('Default'), 32);
    expect(left('None'), 16);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, '<text>Beside</text><list><item title="Row"/></list>');
    expect(left('Row'), left('Beside') + 16);
  });

  testWidgets('an item and a column fill the column they are in', (tester) async {
    await pump(tester, '''
      <column padding="16">
        <item title="Plain" detail="End"/>
        <card padding="0"><item title="Tappable" get="/zoe"><trailing><button label="Go" post="/follow"/></trailing></item></card>
        <column align="center"><text>Middle</text></column>
      </column>''');
    expect(tester.getTopRight(find.text('End')).dx, 800 - 16);
    expect(tester.getTopRight(find.byType(TextButton)).dx, 800 - 16);
    expect(tester.getSize(find.byType(InkWell).first).width, 800 - 32);
    expect(tester.getCenter(find.text('Middle')).dx, 400);
  });

  testWidgets('a quiet item looks different, and can still be tapped', (tester) async {
    await pump(tester, '''
      <list>
        <item title="Usual" icon="home"/>
        <item title="Quiet" icon="bag" tone="secondary" get="/zoe"/>
        <item title="Odd" tone="danger"/>
      </list>''');
    Color? color(String title) => tester.widget<Text>(find.text(title)).style?.color;
    final scheme = Theme.of(tester.element(find.text('Quiet'))).colorScheme;
    expect(color('Quiet'), scheme.onSurfaceVariant);
    expect(tester.widget<Icon>(find.byIcon(Icons.shopping_bag_outlined)).color, scheme.onSurfaceVariant);
    expect(color('Usual'), isNot(color('Quiet')));
    expect(color('Odd'), color('Usual'));
    await tester.tap(find.text('Quiet'));
    await tester.pumpAndSettle();
    expect(find.text('About Zoe'), findsOneWidget);
  });

  testWidgets('any element fits', (tester) async {
    const elements = {
      'image': '<image src="/a.png"/>',
      'progress': '<progress value="0.5"/>',
      'spinner': '<progress/>',
      'toggle': '<toggle name="a" label="Label"/>',
      'stepper': '<stepper name="a" label="Label"/>',
      'picker': '<picker name="a" label="Label"><option value="b" label="B"/></picker>',
      'text-field': '<text-field name="a" label="Label"/>',
      'primary': '<button style="primary" label="Go" post="/follow"/>',
      'column': '<column><text>A</text><badge>B</badge></column>',
      'row': '<row><text>A</text><spacer/><icon name="home"/></row>',
      'menu': '<menu label="More"><button label="Go" post="/follow"/></menu>',
    };
    for (final MapEntry(:key, :value) in elements.entries) {
      for (final slot in ['leading', 'trailing']) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          '<list><item title="Title" subtitle="$key"><$slot>$value</$slot></item></list>',
          settles: false,
        );
        expect(tester.takeException(), isNull, reason: '$key in $slot');
        expect(tester.getSize(find.text('Title')).height, lessThan(40), reason: '$key in $slot leaves room');
      }
    }
  });

  testWidgets('other children are ignored, with one warning', (tester) async {
    final printed = <String?>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    await pump(tester, '<item title="A"><stray/><swipe-actions/></item><item title="B"><stray/></item>');
    debugPrint = original;
    expect(printed.where((line) => line!.contains('<item> ignores <stray>')), hasLength(1));
  });
}
