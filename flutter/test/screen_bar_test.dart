import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/ui/buttons.dart';
import 'package:hyper_native/src/ui/image_view.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

void main() {
  Future<void> open(
    WidgetTester tester,
    String bar, {
    String first = '<image src="/a.jpg"/>',
    ThemeData? theme,
  }) async {
    tester.view.padding = const FakeViewPadding(top: 90);
    addTearDown(tester.view.reset);
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Home"><button label="Go" get="/trip" open="push"/></screen>')
      ..on(
        'GET /trip',
        '<screen title="Trip" bar="$bar"><toolbar><button label="Share" icon="share" get="/s"/></toolbar>$first'
            '<text>Words</text><list>${[for (var i = 0; i < 30; i++) '<item title="Row $i"/>'].join()}</list></screen>',
      );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? ThemeData(platform: TargetPlatform.iOS),
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(catalog: 'test/1'),
          transport: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
  }

  Color? barColor(WidgetTester tester) => tester.widget<AppBar>(find.byType(AppBar).last).backgroundColor;

  testWidgets('an overlay bar gets its background once the picture has scrolled away', (tester) async {
    await open(tester, 'overlay');
    expect(tester.getTopLeft(find.byType(ImageView)), Offset.zero);
    expect(tester.getSize(find.byType(ImageView)).width, 800);
    expect(barColor(tester), Colors.transparent);
    expect(find.text('Trip'), findsNothing);

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(barColor(tester), isNot(Colors.transparent));
    expect(find.text('Trip'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 1500));
    await tester.pumpAndSettle();
    expect(barColor(tester), Colors.transparent);
  });

  testWidgets('a bar with a color of its own shows it only past the picture', (tester) async {
    const blue = Color(0xff003366);
    final theme = ThemeData(
      platform: TargetPlatform.iOS,
      appBarTheme: const AppBarThemeData(backgroundColor: blue, foregroundColor: Colors.white),
    );
    await open(tester, 'overlay', theme: theme);
    expect(barColor(tester), Colors.transparent);
    // White buttons need the color behind them.
    final pill = tester.widget<Material>(
      find.descendant(of: find.byType(BackButton), matching: find.byType(Material)).first,
    );
    expect(pill.color!.withValues(alpha: 1), blue);
    final share = tester.widget<Material>(
      find.descendant(of: find.byType(ToolbarButton), matching: find.byType(Material)).first,
    );
    expect(share.color!.withValues(alpha: 1), blue);

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(barColor(tester), blue);
  });

  testWidgets('a hidden bar still lets a swipe go back', (tester) async {
    await open(tester, 'hidden');
    expect(find.byType(BackButton), findsNothing);
    expect(tester.getTopLeft(find.byType(ImageView)), Offset.zero);
    await tester.dragFrom(const Offset(5, 300), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(find.text('Words'), findsNothing);
    expect(find.text('Go'), findsOneWidget);
  });

  testWidgets('content begins right below a large title', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 90);
    addTearDown(tester.view.reset);
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on('GET /home', '<screen title="Shop" title-display="large"><text>Words</text></screen>');
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry(catalog: 'test/1'),
          transport: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bar = tester.getBottomLeft(find.byType(AppBar).first).dy;
    expect(tester.getTopLeft(find.text('Words')).dy, lessThan(bar + 20));
  });

  testWidgets('without a picture, content stays in the safe area', (tester) async {
    final top = 90 / tester.view.devicePixelRatio;
    await open(tester, 'hidden', first: '');
    expect(tester.getTopLeft(find.text('Words')).dy, greaterThanOrEqualTo(top));
    await tester.pumpWidget(const SizedBox());
    await open(tester, 'overlay', first: '');
    expect(tester.getTopLeft(find.text('Words')).dy, greaterThanOrEqualTo(top + kToolbarHeight));
    expect(find.text('Trip'), findsOneWidget);
  });
}
