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
    await pump(tester, '''
      <screen><form><list><text-field name="name" label="Name"/><hidden name="id" value="7"/></list></form></screen>''');
    expect(find.byType(KeyedSubtree).evaluate().where((each) => each.widget.key == const ValueKey('hidden/1')), isEmpty);
    expect(find.textContaining('hidden'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });
}
