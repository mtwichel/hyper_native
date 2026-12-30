import 'package:flutter/services.dart';

import '../core/sign_in.dart';

/// The system's browser for signing in.
class SignInPage {
  /// [scheme] is where the page comes back to. Android has it in the manifest.
  SignInPage({required this.scheme, required String? Function() save});
  final String? scheme;

  /// What the app saved when it left for the page, if this is the way back.
  String? get saved => null;

  static const _channel = MethodChannel('dev.hypernative/sign_in');

  /// Without an address, waits for a page from before the system ended the app.
  Future<SignInResult> run(Uri? page) async {
    try {
      final arguments = {'url': page?.toString(), 'scheme': scheme};
      final url = await _channel.invokeMethod<String>('signIn', arguments);
      return url == null ? const SignInCancelled() : SignInReturned(url);
    } on PlatformException {
      return const SignInFailed();
    } on MissingPluginException {
      return const SignInFailed();
    }
  }
}
