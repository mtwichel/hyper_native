import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

// Text, pictures and people.
void main() {
  late FakeServer server;

  setUp(() => server = FakeServer()..on('GET /', '<app href="/home"/>'));

  Future<void> show(WidgetTester tester, String xml, {TextDirection direction = TextDirection.ltr}) async {
    server.on('GET /home', '<screen title="Home">$xml</screen>');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Directionality(textDirection: direction, child: child!),
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lines of text align as the nearest column does', (tester) async {
    await show(tester, '''
      <column align="center"><text>a</text><row><text>b</text></row>
        <column><text>c</text></column><column align="trailing"><text>d</text></column>
        <section><text>e</text></section></column>''');
    TextAlign? align(String text) => tester.widget<Text>(find.text(text)).textAlign;
    expect([for (final text in 'abcde'.split('')) align(text)], [
      TextAlign.center,
      TextAlign.center,
      TextAlign.start,
      TextAlign.end,
      TextAlign.start,
    ]);
  });
}
