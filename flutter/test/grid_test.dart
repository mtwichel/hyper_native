import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/grid.dart';
import 'package:hyper_native/src/core/list_part.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

Element parse(String xml) => Element.parse(xml.codeUnits);

void main() {
  late FakeServer server;
  late Set<String> built;

  Future<void> pump(
    WidgetTester tester,
    String content, {
    double width = 600,
    double textScale = 1,
    Map<String, String> answers = const {},
    bool hasOwnGrid = false,
  }) async {
    tester.view
      ..physicalSize = Size(width, 500)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    built = {};
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>');
    answers.forEach(server.on);
    final registry = Registry(catalog: 'test/1')
      ..component('probe', (context, node) {
        built.add(node.string('name')!);
        return SizedBox(height: 50, width: double.infinity, child: Text(node.string('name')!));
      });
    if (hasOwnGrid) registry.component('grid', (context, node) => Text('Own ${node.string('n')}'));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  String probes(int from, int to) => [for (var i = from; i < to; i++) '<probe name="$i"/>'].join();

  /// How many probes are in each line, from the top.
  List<int> lines(WidgetTester tester) {
    final counts = <double, int>{};
    for (final element in find.textContaining(RegExp(r'^\d+$')).evaluate()) {
      final top = tester.getTopLeft(find.byWidget(element.widget)).dy;
      counts[top] = (counts[top] ?? 0) + 1;
    }
    return [for (final top in counts.keys.toList()..sort()) counts[top]!];
  }

  test('a grid has cards of its own', () {
    final screen = parse(
      '<screen><text/><form id="f"><grid id="g"><card/><slot id="s"><card/></slot></grid></form></screen>',
    );
    final part = listParts(screen.children).last as CardsPart;
    expect([for (final (key, _) in part.cards) key], ['#f/#g/card/0', '#f/#g/#s/card/0']);
    expect([for (final element in takenApart(screen.children)) element.id], ['f', 'g']);
  });

  test('a grid has as many columns as fit', () {
    final grid = Grid(parse('<grid/>'));
    expect(
      [
        for (final width in [0.0, 331.0, 332.0, 700.0]) grid.columns(width, textScale: 1),
      ],
      [1, 1, 2, 4],
    );
    expect(grid.columns(700, textScale: 2), 2);
    expect(Grid(parse('<grid min-item-width="100" spacing="0"/>')).columns(700, textScale: 1), 7);
    expect(Grid(parse('<grid min-item-width="900"/>')).columns(700, textScale: 1), 1);
  });

  testWidgets('a grid between other things builds only the lines in view', (tester) async {
    await pump(tester, '<text>Header</text><grid>${probes(0, 1000)}</grid><list><item title="A"/></list>');
    expect(lines(tester).first, 3);
    expect(built.length, inInclusiveRange(9, 60));
    expect(tester.getSize(find.text('0')).width, closeTo((600 - 32 - 24) / 3, 0.1));
  });

  testWidgets('its columns follow the width and the size of the text', (tester) async {
    await pump(tester, '<grid>${probes(0, 4)}</grid>', width: 320);
    expect(lines(tester), [1, 1, 1, 1]);
    tester.view.physicalSize = const Size(600, 500);
    await tester.pumpAndSettle();
    expect(lines(tester), [3, 1]);
  });

  testWidgets('it has fewer columns with large text', (tester) async {
    await pump(tester, '<grid>${probes(0, 4)}</grid>', textScale: 1.5);
    expect(lines(tester), [2, 2]);
  });

  testWidgets('a grid in a column has columns too', (tester) async {
    await pump(tester, '<column><grid>${probes(0, 4)}</grid></column>');
    expect(lines(tester), [3, 1]);
  });

  testWidgets('the last card of a grid loads more', (tester) async {
    await pump(
      tester,
      '<grid id="g">${probes(0, 100)}'
      '<probe name="last" get="/more" trigger="appear" target="#g" swap="append"/></grid>',
      answers: {'GET /more': '<response>${probes(100, 104)}</response>'},
    );
    expect(server.requests, isNot(contains('GET /more')));
    await tester.drag(find.text('0'), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(server.requests.where((request) => request == 'GET /more'), hasLength(1));
    await tester.drag(find.text('last'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('103'), findsOneWidget);
  });

  testWidgets("an app's own grid takes its place everywhere", (tester) async {
    await pump(
      tester,
      '<grid n="1">${probes(0, 3)}</grid><form><grid n="2"/><list><item title="A"/></list></form>'
      '<slot id="s"><grid n="3"/></slot>',
      hasOwnGrid: true,
    );
    for (final n in [1, 2, 3]) {
      expect(find.text('Own $n'), findsOneWidget);
    }
    expect(built, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, '<grid n="4">${probes(0, 3)}</grid>', hasOwnGrid: true);
    expect(find.text('Own 4'), findsOneWidget);
    expect(built, isEmpty);
  });
}
