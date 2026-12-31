import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'cache_storage.dart' show isTest;

/// What every request says about the app and the device, so that the first screen can already fit both.
class Device {
  const Device({this.version, this.build, this.timeZone, this.languages = const []});

  final String? version;
  final String? build;

  /// Such as `Europe/Paris`.
  final String? timeZone;

  /// Best first, such as `fr-CA`.
  final List<String> languages;

  Map<String, String> headers(String platform, {bool canPush = false, bool canRemind = false}) {
    var client = platform;
    for (final (name, value) in [('version', version), ('build', build)]) {
      final safe = (value ?? '').replaceAll(RegExp(r'[^ -~]|["\\]'), '');
      if (safe.isNotEmpty) client += '; $name="$safe"';
    }
    if (canPush) client += '; push';
    if (canRemind) client += '; reminders';
    return {
      'Hyper-Client': client,
      'Hyper-Time-Zone': ?timeZone,
      // The first one counts most: fr-CA, en;q=0.9
      if (languages.isNotEmpty)
        'Accept-Language': [
          for (final (index, language) in languages.take(9).indexed)
            index == 0 ? language : '$language;q=0.${10 - index}',
        ].join(', '),
    };
  }
}

/// Asks the system, which answers later. Until [load] has ended, only the languages are known.
class DeviceReader {
  String? _version;
  String? _build;
  String? _timeZone;

  /// Call it again when the app comes back, since the user may be somewhere else by then.
  Future<void> load() async {
    if (isTest) return;
    await Future.wait([
      _try(() async {
        final info = await PackageInfo.fromPlatform();
        _version = info.version;
        _build = info.buildNumber;
      }),
      _try(() async => _timeZone = (await FlutterTimezone.getLocalTimezone()).identifier),
    ]);
  }

  Device call() => Device(
    version: _version,
    build: _build,
    timeZone: _timeZone,
    languages: [for (final locale in PlatformDispatcher.instance.locales) locale.toLanguageTag()],
  );

  /// Requests go out without what the system doesn't tell.
  Future<void> _try(Future<void> Function() ask) async {
    try {
      await ask();
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
