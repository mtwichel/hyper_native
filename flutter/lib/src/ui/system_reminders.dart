import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/reminder.dart';

/// Reminders as notifications, through the package's own plugin, which there is for Android and iOS.
class SystemReminders implements ReminderCenter {
  static const _channel = MethodChannel('dev.hypernative/reminders');

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Hands over the link of each one that is tapped, and first of the one that started the app.
  Future<void> listen(void Function(String link) open) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') open(call.arguments as String);
    });
    final first = await _call<String>('listen');
    if (first != null) open(first);
  }

  void stop() => _channel.setMethodCallHandler(null);

  @override
  Future<ReminderPermission> allow() async =>
      ReminderPermission.values.asNameMap()[await _call<String>('allow')] ?? ReminderPermission.unavailable;

  @override
  Future<void> set(Reminder reminder) => _call<void>('set', {
    'id': reminder.id,
    'at': reminder.at.millisecondsSinceEpoch,
    'title': reminder.title,
    'message': reminder.message,
    'link': reminder.link,
  });

  @override
  Future<void> remove(String id) => _call<void>('remove', {'id': id});

  @override
  Future<void> removeAll() => _call<void>('removeAll');

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      // It says what the app's settings lack.
      debugPrint('HyperNative: ${error.message}');
      return null;
    }
  }
}
