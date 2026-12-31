import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';
import 'package:hyper_native/src/core/signal.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'fake_server.dart';

/// The same tests as SignalTests.swift.
void main() {
  Signal? parse(Map<String, String> headers) =>
      parseSignal(Response(200, Uri.parse('http://shop.test/'), headers, const []));

  test('an answer asks for a haptic, a sound, both or neither', () {
    expect(parse({'hyper-haptic': 'success', 'hyper-sound': 'paid'}), (
      haptic: Haptic.success,
      sound: 'paid',
    ));
    expect(parse({'hyper-haptic': 'earthquake', 'hyper-sound': 'paid'}), (haptic: null, sound: 'paid'));
    expect(parse({'hyper-haptic': 'earthquake'}), null);
    expect(parse({}), null);
  });

  Future<List<Object?>> pay(WidgetTester tester, Map<String, String> headers, {bool hasPlugin = true}) async {
    final calls = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('Haptic')) calls.add(call.arguments);
      return null;
    });
    const system = MethodChannel('dev.hypernative/system');
    messenger.setMockMethodCallHandler(
      system,
      !hasPlugin
          ? null
          : (call) async {
              calls.add((call.arguments as Map)['asset']);
              return null;
            },
    );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(SystemChannels.platform, null)
        ..setMockMethodCallHandler(system, null);
    });
    final server = FakeServer()
      ..on('GET /', '<app href="/home"/>')
      ..on(
        'GET /home',
        '<screen title="Home"><button label="Pay" post="/pay"/></screen>',
        headers: {'hyper-haptic': 'error'},
      )
      ..on('POST /pay', '', status: 204, headers: headers);
    await tester.pumpWidget(
      MaterialApp(
        home: HyperView(
          url: Uri.parse('http://shop.test/'),
          registry: Registry()..sound('paid', 'assets/paid.wav'),
          transport: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('only the answer to a control counts', (tester) async {
    expect(
      await pay(tester, {'hyper-haptic': 'warning', 'hyper-sound': 'paid'}),
      unorderedEquals(['assets/paid.wav', 'HapticFeedbackType.warningNotification']),
    );
  });

  testWidgets('a sound that the app lacks does nothing', (tester) async {
    expect(await pay(tester, {'hyper-sound': 'other'}), isEmpty);
  });

  testWidgets('a sound does nothing where the plugin is missing', (tester) async {
    expect(await pay(tester, {'hyper-sound': 'paid'}, hasPlugin: false), isEmpty);
  });
}
