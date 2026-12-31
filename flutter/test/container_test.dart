import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// Native state of its own, as a playing video has.
class _Player extends StatefulWidget {
  const _Player(this.name);
  final String name;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  static final started = <String>[];

  @override
  void initState() {
    super.initState();
    started.add(widget.name);
  }

  @override
  Widget build(BuildContext context) => SizedBox(height: 60, child: Text('Player ${widget.name}'));
}

void main() {
  setUp(_PlayerState.started.clear);

  Future<void> pump(WidgetTester tester, String content, {String attributes = ''}) async {
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home" $attributes>$content</screen>')
      ..on('GET /question', '<list id="quiz"><item title="Answer"/></list>')
      ..on('GET /explanation', '<text id="quiz">Because</text>');
    final registry = Registry(catalog: 'test/1')
      ..component('player', (context, node) => _Player(node.string('name') ?? ''));
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  double offset(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).last).position.pixels;

  for (final display in ['inline', 'large']) {
    testWidgets('a swap that adds or removes the only list leaves the rest alone ($display title)', (
      tester,
    ) async {
      final filler = [for (var i = 0; i < 20; i++) '<text>Line $i</text>'].join();
      await pump(
        tester,
        '<player name="a"/><form get="/f" trigger="every 60s">'
        '<button label="Question" get="/question" target="#quiz"/>'
        '<button label="Explanation" get="/explanation" target="#quiz"/>'
        '<text id="quiz">Ready</text><player name="b"/></form>$filler',
        attributes: 'title-display="$display"',
      );
      await tester.drag(find.text('Player b'), Offset(0, display == 'large' ? -160 : -60));
      await tester.pumpAndSettle();
      final before = offset(tester);
      expect(before, greaterThan(0));

      await tester.tap(find.text('Question'));
      await tester.pumpAndSettle();
      expect(find.text('Answer'), findsOneWidget);
      expect(_PlayerState.started, ['a', 'b']);
      expect(offset(tester), before);

      await tester.tap(find.text('Explanation'));
      await tester.pumpAndSettle();
      expect(find.text('Because'), findsOneWidget);
      expect(_PlayerState.started, ['a', 'b']);
      expect(offset(tester), before);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('an empty state is centered in the room that is left, and gives way to a list', (tester) async {
    await pump(
      tester,
      '<player name="a"/><button label="Question" get="/question" target="#quiz"/><empty id="quiz" title="None"/>',
    );
    final body = tester.getRect(find.byType(CustomScrollView));
    final top = tester.getBottomLeft(find.byType(TextButton)).dy + 12;
    expect(tester.getCenter(find.text('None')).dy, moreOrLessEquals((top + body.bottom) / 2, epsilon: 1));
    await tester.tap(find.text('Question'));
    await tester.pumpAndSettle();
    expect(find.text('Answer'), findsOneWidget);
    expect(_PlayerState.started, ['a']);
  });

  testWidgets('a plain list goes from edge to edge, and stays lazy', (tester) async {
    final rows = [for (var i = 0; i < 500; i++) '<player name="$i"/>'].join();
    await pump(tester, '<list style="plain">$rows</list>');
    expect(_PlayerState.started.length, inInclusiveRange(4, 40));
    expect(tester.getTopLeft(find.text('Player 0')).dx, 0);
  });
}
