import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/ui/avatar_view.dart';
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
    expect(
      [for (final text in 'abcde'.split('')) align(text)],
      [TextAlign.center, TextAlign.center, TextAlign.start, TextAlign.end, TextAlign.start],
    );
  });

  const sentence = '''<text>
    By <b> continuing</b> you <i>really <b>do</b></i> accept the <link get="/terms">Ter<i>ms</i></link>
    or <link post="/no">not</link> &lt;b&gt;.
  </text>''';

  testWidgets('a sentence can have bold words and links in it', (tester) async {
    final semantics = tester.ensureSemantics();
    server.on('GET /terms', '<screen title="Conditions"/>');
    await show(tester, sentence);
    final text = tester.widget<RichText>(find.textContaining('By  continuing', findRichText: true));
    expect(
      text.text.toPlainText(),
      matches(RegExp(r'^By  continuing you really do accept the Terms\s+or not <b>\.$')),
    );
    expect(
      find.semantics.byPredicate((node) => node.label == 'not' && node.flagsCollection.isLink),
      findsOne,
    );
    await tester.tapOnText(find.textRange.ofSubstring('Ter'));
    await tester.pumpAndSettle();
    expect(find.text('Conditions'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a text can have a limit on its lines', (tester) async {
    await show(tester, '''
      <text max-lines="2">plain</text><text max-lines="1">with <b>marks</b></text>
      <text max-lines="0">none</text><text max-lines="many">neither</text>''');
    int? lines(String text) =>
        tester.widget<RichText>(find.textContaining(text, findRichText: true)).maxLines;
    expect(
      [
        for (final text in ['plain', 'with', 'none', 'neither']) lines(text),
      ],
      [2, 1, null, null],
    );
  });

  testWidgets('marks in text combine, and an unknown one shows its words', (tester) async {
    await show(
      tester,
      '<text>Use <code>a <b>b</b></code>, <s>not <link get="/c">c<code>d</code></link></s><link get="/e"><s>e</s></link> <nope>f</nope></text>',
    );
    final text = tester.widget<RichText>(find.textContaining('Use a b', findRichText: true)).text;
    expect(text.toPlainText(), 'Use a b, not cde f');
    final styles = <String, TextStyle>{};
    void collect(InlineSpan span, TextStyle around) {
      final style = around.merge(span.style);
      if (span case TextSpan(:final text?)) styles[text] = style;
      if (span case TextSpan(:final children?)) {
        for (final child in children) {
          collect(child, style);
        }
      }
    }

    collect(text, const TextStyle());
    expect(
      [
        for (final MapEntry(:key, :value) in styles.entries)
          if (value.fontFamily == 'monospace') key,
      ],
      ['a ', 'b', 'd'],
    );
    expect(styles['b']!.fontWeight, FontWeight.bold);
    expect(styles['not ']!.decoration, TextDecoration.lineThrough);
    final both = TextDecoration.combine([TextDecoration.lineThrough, TextDecoration.underline]);
    expect(
      [
        for (final part in ['c', 'd', 'e']) styles[part]!.decoration,
      ],
      [both, both, both],
    );
  });

  testWidgets('a quotation has a bar in front', (tester) async {
    await show(tester, '<text style="quote">Simple <b>is</b> better.</text><text style="new">Plain</text>');
    bool hasBar(Widget widget) =>
        widget is Container && (widget.decoration as BoxDecoration?)?.border is BorderDirectional;
    Finder bar(String text) => find.ancestor(
      of: find.textContaining(text, findRichText: true),
      matching: find.byWidgetPredicate(hasBar),
    );
    expect(bar('Simple is better.'), findsOneWidget);
    expect(bar('Plain'), findsNothing);
  });

  testWidgets('links in text can be reached with a keyboard, in order', (tester) async {
    server.on('POST /no', '', status: 204);
    server.on('GET /terms', '', status: 204);
    await show(tester, sentence);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /no');
  });

  Future<void> withPictures(WidgetTester tester, Future<void> Function() body) async {
    debugNetworkImageHttpClientProvider = () => _Pictures();
    addTearDown(PaintingBinding.instance.imageCache.clear);
    try {
      await body();
    } finally {
      debugNetworkImageHttpClientProvider = null;
    }
  }

  /// Decoding a picture takes real time.
  Future<void> load(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  testWidgets('an image has a shape and a fit, and a look when it fails', (tester) async {
    await withPictures(tester, () async {
      await show(
        tester,
        '<row><image src="/a.png" label="A" ratio="2" shape="circle" fit="contain"/>'
        '<image src="/bad.png" label="B" ratio="2"/></row>',
      );
      await load(tester);
      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect([for (final image in images) image.fit], [BoxFit.contain, BoxFit.cover]);
      expect(tester.getSize(find.byType(Image).first).aspectRatio, 1);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(find.bySemanticsLabel('A'), findsOneWidget);
      expect(find.bySemanticsLabel('B'), findsOneWidget);
    });
  });

  testWidgets('an image opens full screen, where it can be enlarged', (tester) async {
    await withPictures(tester, () async {
      await show(tester, '<image src="/a.png" label="A" zoom="true"/>');
      await load(tester);
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    });
  });

  test('initials come from the first and last word', () {
    const expected = {
      'Ada Lovelace': 'AL',
      'Ada King  Lovelace': 'AL',
      ' ada ': 'A',
      'Zoë': 'Z',
      'élodie du Pont': 'ÉP',
      '山田 太郎': '山太',
      '👩‍🚀 Sally': '👩‍🚀S',
      '': '',
      ' ': '',
    };
    expect({for (final name in expected.keys) name: initials(name)}, expected);
  });

  testWidgets('an avatar shows initials without a picture, or when it fails', (tester) async {
    await withPictures(tester, () async {
      await show(
        tester,
        '<row><avatar name="Ada Lovelace"/><avatar name="Bo" src="/bad.png"/><avatar name="Cy" src="/a.png"/></row>',
      );
      await load(tester);
      expect(find.text('AL'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('C'), findsNothing);
      expect(find.bySemanticsLabel('Cy'), findsOneWidget);
    });
  });

  testWidgets('a stack of avatars shows how many more, and is read once', (tester) async {
    const stack =
        '<row><avatar-stack max="2"><avatar name="Ada B"/><avatar name="Cy"/><avatar name="Di"/></avatar-stack></row>';
    for (final direction in TextDirection.values) {
      await show(tester, stack, direction: direction);
      expect(find.bySemanticsLabel('Ada B, Cy, Di'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Ada')), findsOneWidget);
      final [first, second, more] = [
        for (final text in ['AB', 'C', '+1']) tester.getCenter(find.text(text)).dx,
      ];
      final step = moreOrLessEquals(direction == TextDirection.ltr ? 34 : -34, epsilon: 1);
      expect([second - first, more - second], [step, step]);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('avatars in a row take the space they need, and text gets the rest', (tester) async {
    final people = [for (final name in 'ABCDE'.split('')) '<avatar name="$name"/>'].join();
    await show(
      tester,
      '<row><avatar name="F" size="small"/><avatar name="G"/><avatar name="H" size="large"/><avatar-stack max="3">$people</avatar-stack></row>'
      '<row><icon name="heart"/><text>${'Long text ' * 20}</text></row>',
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopRight(find.textContaining('Long text')).dx,
      greaterThan(tester.getSize(find.byType(Scaffold)).width - 40),
    );
  });

  testWidgets('cards, banners and chips, which can be controls', (tester) async {
    server.on('POST /fix', '<update target="#b" title="Fixed"/>');
    server.on('POST /chip', '', status: 204);
    server.on('GET /x', '<screen title="Next"/>');
    await show(tester, """
      <banner id="b" tone="danger" icon="info" title="Broken" message="Sorry"><button label="Fix" post="/fix"/></banner>
      <row wrap="true"><chip tone="success" icon="check">Paid</chip><spacer/><chip post="/chip">Tap</chip></row>
      <card get="/x"><text>In a card</text><button label="Inner" post="/chip"/></card>""");
    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();
    expect(find.text('Fixed'), findsOneWidget);
    await tester.tap(find.text('Paid'));
    await tester.tap(find.text('Tap'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /chip');
    await tester.tap(find.text('In a card'));
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('a row wraps, also with large text and from right to left', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final chips = [for (var i = 0; i < 12; i++) '<chip>Label $i</chip>'].join();
    await show(tester, '<card><row wrap="true">$chips</row></card>', direction: TextDirection.rtl);
    final [first, second, last] = [
      for (final i in [0, 1, 11]) tester.getCenter(find.text('Label $i')),
    ];
    expect(second.dx, lessThan(first.dx));
    expect(second.dy, first.dy);
    expect(last.dy, greaterThan(first.dy));
  });

  testWidgets('an empty state takes buttons, and a picture in place of its icon', (tester) async {
    server.on('POST /add', '', status: 204);
    await show(tester, """
      <empty title="No friends yet" message="Add one" icon="home">
        <avatar name="Ada Lovelace"/><button label="Add" style="primary" post="/add"/><button label="Not now" post="/no"/>
      </empty>""");
    expect(find.byIcon(Icons.home_outlined), findsNothing);
    final heights = [
      for (final text in ['AL', 'No friends yet', 'Add one', 'Add', 'Not now'])
        tester.getCenter(find.text(text)).dy,
    ];
    expect(heights, [...heights]..sort());
    for (final text in ['AL', 'No friends yet', 'Add', 'Not now']) {
      expect(tester.getCenter(find.text(text)).dx, moreOrLessEquals(400, epsilon: 1), reason: text);
    }
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /add');
  });

  testWidgets('an empty state scrolls when the text is large', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final long = List.filled(60, 'words').join(' ');
    await show(tester, '<empty title="Nothing" message="$long"><button label="Add" post="/add"/></empty>');
    expect(find.text('Add').hitTestable(), findsNothing);
    await tester.drag(find.text('Nothing'), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Add').hitTestable(), findsOneWidget);
  });
}

/// Answers with a picture of one pixel, or not at all for an address with `bad` in it.
class _Pictures extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PictureRequest(url.path.contains('bad') ? 404 : 200);
}

class _PictureRequest extends Fake implements HttpClientRequest {
  _PictureRequest(this.status);
  final int status;
  @override
  final HttpHeaders headers = _NoHeaders();
  @override
  Future<HttpClientResponse> close() async => _PictureResponse(status);
}

/// Throws if anything adds a header, such as a cookie or token.
class _NoHeaders extends Fake implements HttpHeaders {}

class _PictureResponse extends Fake implements HttpClientResponse {
  _PictureResponse(this.statusCode);
  static final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );
  @override
  final int statusCode;
  @override
  int get contentLength => _pixel.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(_pixel).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as E;
}
