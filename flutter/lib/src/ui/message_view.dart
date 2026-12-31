import 'package:material_ui/material_ui.dart' hide Element;

import '../core/message.dart';
import 'bars.dart';
import 'server_colors.dart';

/// Flutter reads it aloud.
SnackBar messageBar(BuildContext context, Message message) {
  final scheme = Theme.of(context).colorScheme;
  final tones = Theme.of(context).extension<ServerTones>();
  final (color, content) = switch (message.tone) {
    MessageTone.accent => (scheme.primary, scheme.onPrimary),
    MessageTone.secondary => (scheme.surfaceContainerHighest, scheme.onSurface),
    MessageTone.success when tones?.success != null => (tones!.success, readableOn(tones.success!)),
    MessageTone.warning when tones?.warning != null => (tones!.warning, readableOn(tones.warning!)),
    MessageTone.success => (const Color(0xFF2E7D32), Colors.white),
    MessageTone.warning => (const Color(0xFF8F4E00), Colors.white),
    MessageTone.danger => (scheme.error, scheme.onError),
    null => (null, null),
  };
  return SnackBar(
    backgroundColor: color,
    content: Text(message.text, style: content == null ? null : TextStyle(color: content)),
    action: switch (message.action) {
      (:final label, :final run) => SnackBarAction(label: label, onPressed: run),
      null => null,
    },
    persist: false,
    duration: Duration(seconds: message.text.length > 60 || message.action != null ? 10 : 4),
  );
}
