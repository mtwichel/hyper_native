import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/open_sections.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

Element section(String attributes, [String content = '']) =>
    Element.parse('<section collapsible="true" $attributes>$content</section>'.codeUnits);

void main() {
  late FakeServer server;

  Future<void> pump(WidgetTester tester, String content, [Map<String, String> answers = const {}]) async {
    server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home">$content</screen>');
    answers.forEach(server.on);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: Registry(), transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  test('the server says how a section starts', () {
    final sections = OpenSections();
    expect(sections.isOpen(section('header="A"')), isFalse);
    expect(sections.isOpen(section('header="A" expanded="true"')), isTrue);
    expect(sections.isOpen(section('')), isTrue);
    expect(sections.isOpen(Element.parse('<section header="A"/>'.codeUnits)), isTrue);
  });

  test("the user's choice holds for the same section, by its id or header", () {
    final sections = OpenSections()..toggle(section('header="A"'));
    expect(sections.isOpen(section('header="A"')), isTrue);
    expect(sections.isOpen(section('header="B"')), isFalse);
    sections.toggle(section('id="s" header="C" expanded="true"'));
    expect(sections.isOpen(section('id="s" header="New name" expanded="true"')), isFalse);
  });

  test('an error opens a section, which then stays open', () {
    final sections = OpenSections();
    Element field(String error) => section('header="A"', '<column><text-field name="a" $error/></column>');
    final first = field('error="Too short"');
    expect(sections.isOpen(first), isTrue);
    sections.toggle(first);
    expect(sections.isOpen(first), isFalse);
    expect(sections.isOpen(field('error="Too short"')), isTrue);
    expect(sections.isOpen(field('')), isTrue);
  });

  for (final (place, before, after) in [
    ('a list', '<list>', '</list>'),
    ('a column', '<column>', '</column>'),
    ('a list in a column', '<column><list>', '</list></column>'),
  ]) {
    testWidgets('a tap opens and closes a section in $place, with no request', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        '$before<section header="More" footer="Foot" collapsible="true"><item title="Row"/></section>$after',
      );
      expect(find.text('Row'), findsNothing);
      expect(
        tester.getSemantics(find.text('More')),
        isSemantics(
          label: 'More',
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
        ),
      );
      final requests = server.requests.length;
      await tap(tester, 'More');
      expect(find.text('Row'), findsOneWidget);
      expect(find.text('Foot'), findsOneWidget);
      expect(tester.getSemantics(find.text('More')), isSemantics(hasExpandedState: true, isExpanded: true));
      await tap(tester, 'More');
      expect(find.text('Row'), findsNothing);
      expect(server.requests, hasLength(requests));
      semantics.dispose();
    });
  }

  testWidgets('a section after a closed one keeps its header', (tester) async {
    await pump(
      tester,
      '<list><section header="More" collapsible="true"><item title="Row"/></section>'
      '<section header="Next"><item title="Shown"/></section></list>',
    );
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Shown'), findsOneWidget);
  });

  testWidgets('what the user opened stays open when a swap brings the same section', (tester) async {
    const more = '<section header="More" collapsible="true"><item title="Row"/></section>';
    await pump(tester, '<list id="l">$more</list><button label="Again" post="/again"/>', {
      'POST /again': '<update target="#l" swap="inner">$more<item title="Last"/></update>',
    });
    await tap(tester, 'More');
    await tap(tester, 'Again');
    expect(find.text('Last'), findsOneWidget);
    expect(find.text('Row'), findsOneWidget);
  });

  testWidgets('inputs in a closed section are sent, and an error opens it', (tester) async {
    String form([String error = '']) =>
        '<form id="f" post="/save" target="this"><list><section header="More" collapsible="true">'
        '<text-field name="a" value="1" $error/></section></list><button label="Save" submit=""/></form>';
    await pump(tester, form(), {'POST /save': form('error="Too short"')});
    await tap(tester, 'More');
    await tester.enterText(find.byType(TextField), '2');
    await tap(tester, 'More');
    expect(find.byType(TextField), findsNothing);
    await tap(tester, 'Save');
    expect(server.requests.last, contains('a=2'));
    expect(find.text('Too short'), findsOneWidget);
  });
}
