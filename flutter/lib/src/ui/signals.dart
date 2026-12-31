import 'package:flutter/services.dart';

import '../core/signal.dart';
import 'external.dart';

/// Gives a [Signal] to the user. [sounds] are the assets of the app's own sounds.
///
/// The system's settings decide whether anything comes of it, and a device that can't leaves it out.
Future<void> giveSignal(Signal signal, Map<String, String> sounds) async {
  final asset = sounds[signal.sound];
  await Future.wait([
    if (asset != null) playSound(asset),
    ?switch (signal.haptic) {
      Haptic.success => HapticFeedback.successNotification(),
      Haptic.warning => HapticFeedback.warningNotification(),
      Haptic.error => HapticFeedback.errorNotification(),
      null => null,
    },
  ]);
}
