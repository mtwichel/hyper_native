import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// What a user sees of forms. Their rules are in forms_test.dart.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  Future<void> pump(WidgetTester tester, String screen) async {
    server.on('GET /home', screen);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a hidden value takes no space', (tester) async {
    await pump(
      tester,
      '''
      <screen><form><list><text-field name="name" label="Name"/><hidden name="id" value="7"/></list></form></screen>''',
    );
    expect(
      find.byType(KeyedSubtree).evaluate().where((each) => each.widget.key == const ValueKey('hidden/1')),
      isEmpty,
    );
    expect(find.textContaining('hidden'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  Future<void> openEdit(WidgetTester tester, String how) async {
    server.on('GET /edit', '''
      <screen title="Edit"><form post="/save" guard="Discard changes?"><list><text-field name="a" label="Name"/></list>
      </form></screen>''');
    await pump(
      tester,
      '<screen title="Home"><list><item title="Change" get="/edit" open="$how"/></list></screen>',
    );
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, String label) async {
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Edit').hitTestable(), label == 'Cancel' ? findsOneWidget : findsNothing);
  }

  for (final (name, close) in <(String, Future<void> Function(WidgetTester))>[
    ('swiping', (tester) => tester.fling(find.text('Edit'), const Offset(0, 500), 2000)),
    (
      'dragging slowly',
      (tester) => tester.timedDrag(find.text('Edit'), const Offset(0, 450), const Duration(seconds: 2)),
    ),
    ('a tap beside it', (tester) => tester.tapAt(const Offset(400, 5))),
    ('the back button', (tester) => tester.binding.handlePopRoute()),
  ]) {
    testWidgets('$name asks before it closes a sheet with changes', (tester) async {
      await openEdit(tester, 'sheet');
      await tester.enterText(find.byType(TextField), 'x');
      final place = tester.getTopLeft(find.text('Edit'));
      await close(tester);
      await tester.pumpAndSettle();
      await answer(tester, 'Cancel');
      expect(tester.getTopLeft(find.text('Edit')), place, reason: 'it comes back');
      expect(find.text('x'), findsOneWidget);
      await close(tester);
      await tester.pumpAndSettle();
      await answer(tester, 'Discard');
      expect(find.text('Change').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('an unchanged sheet closes at once', (tester) async {
    await openEdit(tester, 'sheet');
    await tester.fling(find.text('Edit'), const Offset(0, 500), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Discard changes?'), findsNothing);
  });

  testWidgets(
    'an iOS edge swipe asks before it closes a screen with changes',
    (tester) async {
      await openEdit(tester, 'push');
      await tester.enterText(find.byType(TextField), 'x');
      await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
      await tester.pumpAndSettle();
      await answer(tester, 'Cancel');
      expect(tester.getTopLeft(find.byType(TextField)).dx, lessThan(50));
      await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
      await tester.pumpAndSettle();
      await answer(tester, 'Discard');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
