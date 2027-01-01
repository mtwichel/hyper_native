import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// Has native state of its own.
class _Player extends StatefulWidget {
  const _Player(this.song);
  final String song;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  Widget build(BuildContext context) => SizedBox(height: 60, child: Text(widget.song));
}

/// The same rules as AccessoryTests.swift, AccessoryTest.kt and accessory.test.ts, in the same order.
void main() {
  late FakeServer server;

  String shell([String inside = '']) =>
      '''
    <app>
      <tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/>
      <accessory id="now">$inside</accessory>
    </app>''';
  const player = '<player id="player" song="Blue" get="/playing" open="sheet"/>';

  setUp(() {
    server = FakeServer()
      ..on('GET /', shell())
      ..on('GET /home', '''
        <screen title="At home">
          <button label="Play" post="/play"/><button label="Next" post="/next"/><button label="Stop" post="/stop"/>
          <button label="Ask" post="/ask"/><button label="Item" get="/item" open="push"/><button label="Leave" post="/leave"/>
        </screen>''')
      ..on('GET /item', '<screen title="An item"><text>In it</text></screen>')
      ..on('GET /more', '<screen title="And more"/>')
      ..on('GET /playing', '<screen title="Playing"><button label="Pause" post="/next"/></screen>')
      ..on('POST /play', '<update target="#now" swap="inner">$player</update>')
      ..on('POST /next', '<update target="#player" song="Green"/>')
      ..on('POST /stop', '<update target="#now" swap="inner"/>')
      ..on(
        'POST /ask',
        '<update target="#now" swap="inner"><button label="Cancel it" confirm="Sure?" post="/lost"/></update>',
      )
      ..on('POST /leave', '<app href="/welcome"/>')
      ..on('GET /welcome', '<screen title="Welcome"/>');
  });

  Future<void> pump(WidgetTester tester, [Size size = const Size(400, 800)]) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final registry = Registry()..component('player', (_, node) => _Player(node.string('song') ?? ''));
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(url: Uri.parse('http://shop.test/'), registry: registry, transport: server),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable().last);
    await tester.pumpAndSettle();
  }

  final place = find.byType(_Player);

  testWidgets('it is filled, changed and emptied, and takes no room while empty', (tester) async {
    await pump(tester);
    final bottom = tester.getBottomLeft(find.byType(IndexedStack)).dy;
    expect(bottom, tester.getTopLeft(find.byType(NavigationBar)).dy);
    await tap(tester, 'Play');
    expect(find.text('Blue').hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(IndexedStack)).dy, bottom - 60);
    await tap(tester, 'Next');
    expect(find.text('Green'), findsOneWidget);
    await tap(tester, 'Stop');
    expect(place, findsNothing);
    expect(tester.getBottomLeft(find.byType(IndexedStack)).dy, bottom);
  });

  testWidgets('it stays the same through pushes, changes of tab and of size', (tester) async {
    server.on('GET /', shell(player));
    await pump(tester);
    final state = tester.state(place);
    await tap(tester, 'Item');
    expect(find.text('An item').hitTestable(), findsOneWidget);
    await tap(tester, 'More');
    expect(find.text('And more').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(tester.state(place), same(state));
    // Beside the rail, down to the edge of the window.
    final rail = tester.getRect(find.byType(NavigationRail));
    expect(tester.getRect(place), Rect.fromLTRB(rail.right, 740, 1000, 800));
  });

  testWidgets('what it opens belongs to the visible screen, and is over it', (tester) async {
    server.on('GET /', shell(player));
    await pump(tester);
    await tap(tester, 'More');
    await tap(tester, 'Blue');
    expect(find.text('Playing').hitTestable(), findsOneWidget);
    expect(find.text('Blue').hitTestable(), findsNothing);
    await tap(tester, 'Pause');
    expect(find.text('Green'), findsOneWidget);
  });

  testWidgets('its questions and errors show on the visible screen', (tester) async {
    await pump(tester);
    await tap(tester, 'Ask');
    await tap(tester, 'Item');
    await tap(tester, 'Cancel it');
    expect(find.text('Sure?'), findsOneWidget);
    expect(server.requests, isNot(contains('POST /lost')));
    await tap(tester, 'Cancel it');
    expect(server.requests, contains('POST /lost'));
    expect(find.text('In it').hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('signing in or out clears it', (tester) async {
    server.on('GET /', shell(player));
    await pump(tester);
    await tap(tester, 'Leave');
    expect(find.text('Welcome'), findsOneWidget);
    expect(place, findsNothing);
  });

  testWidgets('an app without tabs has one too', (tester) async {
    server.on('GET /', '<app href="/home"><accessory id="now">$player</accessory></app>');
    await pump(tester);
    await tap(tester, 'Item');
    expect(tester.getRect(place), const Rect.fromLTRB(0, 740, 400, 800));
  });

  testWidgets('the tabs below it have the room for the home indicator', (tester) async {
    server.on('GET /', shell(player));
    tester.view.padding = const FakeViewPadding(bottom: 34);
    await pump(tester);
    final tabs = tester.getTopLeft(find.byType(NavigationBar)).dy;
    expect(tabs - tester.getBottomLeft(find.byType(_Player)).dy, 0);
  });
}
