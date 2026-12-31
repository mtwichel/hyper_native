import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// What a component can do. NodeTest.kt, NodeTests.swift and node.test.ts have the same.
void main() {
  late FakeServer server;
  late Map<String, Node> nodes;

  Future<void> pump(WidgetTester tester, String xml) async {
    nodes = {};
    server = FakeServer()
      ..on('GET /', '<app href="/menu/latte"/>')
      ..on('GET /menu/latte', '<screen title="Latte">$xml</screen>');
    Widget own(BuildContext context, Node node) {
      nodes[node.string('name') ?? ''] = node;
      return const SizedBox(height: 10);
    }

    final registry = Registry()
      ..icon('cup', Icons.local_cafe)
      ..icon('play', Icons.sailing)
      ..component('own', own)
      ..input('find', own);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an address starts from its screen', (tester) async {
    await pump(
      tester,
      '<own a="a.png" b="/a.png?b=1" c="https://cdn.test/a.png" d="javascript:alert(1)" e="file:///etc/hosts" f="http://["/>',
    );
    String? url(String name) => nodes['']!.url(name)?.toString();
    expect(url('a'), 'http://shop.test/menu/a.png');
    expect(url('b'), 'http://shop.test/a.png?b=1');
    expect(url('c'), 'https://cdn.test/a.png');
    for (final name in ['d', 'e', 'f', 'missing']) {
      expect(url(name), isNull);
    }
  });

  testWidgets('icons come from the registry', (tester) async {
    await pump(tester, '<own icon="cup" other="nope"/>');
    final node = nodes['']!;
    expect(node.icon('icon'), Icons.local_cafe);
    expect(node.iconNamed('cup'), Icons.local_cafe);
    expect(node.icon('other'), node.iconNamed('question'));
    expect(node.icon('missing'), isNull);
    expect(node.iconNamed('play'), Icons.sailing, reason: 'an icon of the app wins');
  });

  testWidgets('only a row of a list itself is a row', (tester) async {
    await pump(tester, '''
      <own name="outside"/>
      <list>
        <own name="loose"/>
        <section><own name="in section"/><row><own name="in row"/></row><column><own name="in column"/></column></section>
        <nope><fallback><own name="fallback"/></fallback></nope>
      </list>''');
    expect(
      {for (final MapEntry(:key, :value) in nodes.entries) key: value.isRow},
      {
        'outside': false,
        'loose': true,
        'in section': true,
        'in row': false,
        'in column': false,
        'fallback': true,
      },
    );
  });

  testWidgets('an input can wait while the user types', (tester) async {
    await pump(tester, '<find name="q" get="/results" target="#none"/>');
    final node = nodes['q']!;
    server.requests.clear();
    node.enter('l', delay: Node.typingDelay);
    node.enter('la', delay: Node.typingDelay);
    await tester.pump(const Duration(milliseconds: 200));
    expect(server.requests, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(server.requests, ['GET /results?q=la']);
  });
}
