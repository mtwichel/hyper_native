import 'package:flutter/foundation.dart';

final _warned = <String>{};

/// Tells whoever runs a debug build about markup that can't work, once for each message.
void warn(String message) {
  if (kDebugMode && _warned.add(message)) debugPrint('HyperNative: $message');
}
