import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native_map/hyper_native_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart' hide Element;

/// Answers from a table, and remembers what it was asked.
class FakeServer implements Transport {
  final answers = <String, String>{};
  final requests = <String>[];

  @override
  Future<Response> send(Request request) async {
    final key = '${request.method} ${request.url.path}';
    requests.add(key);
    final xml = answers[key];
    return Response(xml == null ? 404 : 200, request.url, {
      if (xml != null) 'content-type': 'application/vnd.hyper+xml; charset=utf-8',
    }, utf8.encode(xml ?? ''));
  }
}

const shops = '''
  <map id="shops" label="Shops near you">
    <pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" get="/shops/soho" target="#none"/>
    <slot id="more"><pin latitude="51.45" longitude="-0.2" title="Putney" selected="true"/></slot>
    <pin latitude="91" longitude="0" title="Nowhere"/>
    <pin title="Nowhere"/>
    <fallback><text>Old</text></fallback>
  </map>''';

/// What a map shows, and what a pin does. MapTest.kt, MapTests.swift and map.test.ts have the same.
void main() {
  const tiles = MapTiles(
    url: 'https://tiles.test/{z}/{x}/{y}.png',
    attribution: {'© Mapmakers': 'https://maps.test/copyright'},
  );

  Future<FakeServer> pump(
    WidgetTester tester,
    String xml, {
    Registry? registry,
    HyperWords words = const HyperWords(),
  }) async {
    final server = FakeServer()
      ..answers['GET /'] = '<app href="/shops"/>'
      ..answers['GET /shops'] = '<screen title="Shops">$xml</screen>';
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: registry ?? (Registry()..addMap(tiles)),
          transport: server,
          words: words,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  MapCamera camera(WidgetTester tester) => MapCamera.of(tester.element(find.byType(MarkerLayer)));

  testWidgets('shows all pins at first', (tester) async {
    await pump(tester, shops);
    final MapCamera(:visibleBounds, :zoom) = camera(tester);
    expect(visibleBounds.contains(const LatLng(51.51, -0.13)), isTrue);
    expect(visibleBounds.contains(const LatLng(51.45, -0.2)), isTrue);
    expect(zoom, greaterThan(9));
    expect(tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers, hasLength(2));
  });

  testWidgets('a screen reader can reach each pin', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, shops);
    expect(find.bySemanticsLabel('Shops near you'), findsOne);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Soho')),
      isSemantics(label: 'Soho', isButton: true, isSelected: false, hasTapAction: true),
    );
    // It has nothing to do.
    expect(
      tester.getSemantics(find.bySemanticsLabel('Putney')),
      isSemantics(label: 'Putney', isButton: false, isSelected: true, hasTapAction: false),
    );
    semantics.dispose();
  });

  testWidgets('a map and a pin without a name have the words of the app', (tester) async {
    final semantics = tester.ensureSemantics();
    const unnamed = '<map><pin latitude="51.51" longitude="-0.13"/></map>';
    await pump(
      tester,
      unnamed,
      words: const HyperWords(map: 'Karte', pin: 'Stecknadel'),
    );
    expect(find.bySemanticsLabel('Karte'), findsOne);
    expect(find.bySemanticsLabel('Stecknadel'), findsOne);
    semantics.dispose();
  });

  testWidgets('a pin runs its control', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = await pump(tester, shops.replaceFirst('target="#none"', 'open="sheet"'));
    server.answers['GET /shops/soho'] = '<screen title="Soho"><text>Open until 6</text></screen>';
    await tester.tap(find.bySemanticsLabel('Soho'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'GET /shops/soho');
    expect(find.text('Open until 6'), findsOne);
    semantics.dispose();
  });

  testWidgets('an update changes the pins and not the camera', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = await pump(tester, shops);
    server.answers['GET /shops/soho'] = '''
      <response>
        <update target="#soho" selected="true"/>
        <update target="#more" swap="inner"><pin latitude="40.7" longitude="-74" title="New York"/></update>
      </response>''';
    final before = camera(tester);
    // As a screen reader does it.
    tester.semantics.performAction(find.semantics.byLabel('Soho'), SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.bySemanticsLabel('Soho')), isSemantics(isSelected: true));
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
    expect(markers.map((marker) => marker.point), [const LatLng(40.7, -74), const LatLng(51.51, -0.13)]);
    expect(camera(tester).center, before.center);
    expect(camera(tester).zoom, before.zoom);
    semantics.dispose();
  });

  testWidgets('pins that come later are all shown, once', (tester) async {
    final server = await pump(tester, '<button label="Find" get="/find" target="#none"/><map id="shops"/>');
    server.answers['GET /find'] = '<response><update target="#shops" swap="inner"><pin latitude="51.51" longitude="-0.13" title="Soho"/></update></response>';
    await tester.tap(find.text('Find'));
    await tester.pumpAndSettle();
    expect(camera(tester).visibleBounds.contains(const LatLng(51.51, -0.13)), isTrue);
    expect(camera(tester).zoom, 15);
  });

  testWidgets('a drag moves the map and not the screen', (tester) async {
    await pump(tester, '$shops<column>${'<text>Line</text>' * 60}</column>');
    final before = camera(tester).center;
    final top = tester.getTopLeft(find.byType(FlutterMap));
    await tester.drag(find.byType(FlutterMap), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(FlutterMap)), top);
    expect(camera(tester).center.latitude, lessThan(before.latitude));
  });

  testWidgets('says who made the map', (tester) async {
    await pump(tester, shops);
    expect(find.text('© Mapmakers'), findsOne);
  });

  testWidgets('an app without the package shows the fallback', (tester) async {
    await pump(tester, shops, registry: Registry());
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Old'), findsOne);
  });
}
