import 'transport.dart';

enum Haptic { success, warning, error }

/// What the user feels or hears when an answer arrives. [sound] is the name of one that the app has registered.
typedef Signal = ({Haptic? haptic, String? sound});

/// Null if the answer asks for neither.
Signal? parseSignal(Response response) {
  final haptic = Haptic.values.asNameMap()[response.headers['hyper-haptic']];
  final sound = response.headers['hyper-sound'];
  return haptic == null && sound == null ? null : (haptic: haptic, sound: sound);
}
