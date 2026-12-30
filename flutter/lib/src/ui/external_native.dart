import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/message.dart';

/// Opens an address outside the app. Returns what to tell the user if that didn't work.
Future<Message?> openOutside(Uri url) async {
  var isOpen = false;
  try {
    isOpen = await launchUrl(url, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // Nothing can open it.
  }
  return isOpen ? null : Message('No app on this device can open this.');
}

/// Opens the system's share sheet. False if there is none.
Future<bool> shareOutside(String text) async {
  try {
    // Flutter's own, which its text fields use. SystemChannels.platform wouldn't say that it is missing.
    await const MethodChannel('flutter/platform', JSONMethodCodec()).invokeMethod<void>('Share.invoke', text);
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
