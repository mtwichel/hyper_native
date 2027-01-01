import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/files.dart';
import '../core/location.dart';
import '../core/message.dart';
import '../core/shared.dart';
import '../core/words.dart';

/// Opens an address outside the app. Returns what to tell the user if that didn't work.
Future<Message?> openOutside(Uri url, HyperWords words) async {
  var isOpen = false;
  try {
    isOpen = await launchUrl(url, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // Nothing can open it.
  }
  return isOpen ? null : Message(words.noApp);
}

/// What the package's own plugin does, which there is for Android and iOS.
const _system = MethodChannel('dev.hypernative/system');

/// The same picture, with no side longer than [pixels]. Null if it is no larger, or can't be read here.
Future<PickedFile?> shrinkImage(PickedFile file, int pixels) async {
  try {
    final bytes = Uint8List.fromList(await file.read());
    final answer = await _system.invokeMapMethod<String, Object>('shrink', {
      'bytes': bytes,
      'type': file.type,
      'pixels': pixels,
    });
    if (answer case {'bytes': final Uint8List bytes, 'type': final String type}) {
      return shrunk(file, type: type, bytes: bytes);
    }
  } on MissingPluginException {
    // Such as on a desktop.
  } on Exception catch (error) {
    debugPrint('HyperNative: $error');
  }
  return null;
}

/// Opens the system's share sheet. False if there is none.
Future<bool> shareOutside(Shared shared) async {
  final Shared(:text, :url, :subject) = shared;
  try {
    if (url != null || subject != null) {
      await _system.invokeMethod<void>('share', {'text': text, 'url': url, 'subject': subject});
      return true;
    }
  } on MissingPluginException {
    // Such as on a desktop.
  } on PlatformException {
    return false;
  }
  try {
    // Flutter's own, which its text fields use. SystemChannels.platform wouldn't say that it is missing.
    await const MethodChannel(
      'flutter/platform',
      JSONMethodCodec(),
    ).invokeMethod<void>('Share.invoke', shared.fullText);
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Plays a sound of the app's as the system does its own: silent when the phone is, and on top of any music.
Future<void> playSound(String asset) async {
  try {
    await _system.invokeMethod<void>('sound', {'asset': asset});
  } on MissingPluginException {
    // Such as on a desktop.
  } on PlatformException catch (error) {
    debugPrint('HyperNative: $error');
  }
}

/// Asks the system where the user is, which asks the user whether it may.
Future<Location> locateUser({required bool isPrecise}) async {
  try {
    final answer = await _system.invokeMethod<Object>('locate', {'isPrecise': isPrecise});
    if (answer case {
      'latitude': final double latitude,
      'longitude': final double longitude,
      'accuracy': final double accuracy,
    }) {
      return GrantedLocation(latitude, longitude, accuracy);
    }
    if (answer == 'denied') return const NoLocation.denied();
  } on MissingPluginException {
    // Such as on a desktop.
  } on PlatformException catch (error) {
    // It says what the app's settings lack.
    debugPrint('HyperNative: ${error.message}');
  }
  return const NoLocation.unavailable();
}
