import 'package:material_ui/material_ui.dart' hide Element;

import '../core/server_theme.dart';

/// The server's colors for tones that a [ColorScheme] has no place for.
class ServerTones extends ThemeExtension<ServerTones> {
  const ServerTones({this.success, this.warning});

  final Color? success;
  final Color? warning;

  @override
  ServerTones copyWith({Color? success, Color? warning}) =>
      ServerTones(success: success ?? this.success, warning: warning ?? this.warning);

  @override
  ServerTones lerp(ServerTones? other, double t) => ServerTones(
    success: Color.lerp(success, other?.success, t),
    warning: Color.lerp(warning, other?.warning, t),
  );

  @override
  bool operator ==(Object other) =>
      other is ServerTones && other.success == success && other.warning == warning;

  @override
  int get hashCode => Object.hash(success, warning);
}

/// Black or white, whichever is easier to read on [color].
Color readableOn(Color color) => color.computeLuminance() > 0.179 ? Colors.black : Colors.white;

/// The app's [own] theme, with the colors that the [server] has sent in place of its own.
ThemeData mergeTheme(ThemeData own, ServerTheme server) {
  if (server.colors.isEmpty) return own;
  final scheme = own.colorScheme;
  final isDark = own.brightness == Brightness.dark;
  Color? pick(String name) => switch (server.colors[name]) {
    (:final light, :final dark) => Color(isDark ? dark : light),
    null => null,
  };
  Color? fill(Color? color) =>
      color == null ? null : Color.alphaBlend(color.withValues(alpha: 0.2), scheme.surface);
  Color? on(Color? color) => color == null ? null : readableOn(color);

  final accent = pick('accent');
  final danger = pick('danger');
  final row = pick('row');
  return own.copyWith(
    // The accent and danger bring the colors that Material pairs with them, or the old ones would show
    // next to them.
    colorScheme: scheme.copyWith(
      primary: accent,
      onPrimary: on(accent),
      primaryContainer: fill(accent),
      onPrimaryContainer: on(fill(accent)),
      // Such as the label of the selected tab.
      secondary: accent,
      onSecondary: on(accent),
      secondaryContainer: fill(accent),
      onSecondaryContainer: on(fill(accent)),
      surfaceTint: accent,
      surfaceContainerLow: pick('background'),
      // See `rowColor`.
      surfaceContainerLowest: isDark ? null : row,
      surfaceContainerHigh: isDark ? row : null,
      onSurfaceVariant: pick('secondary'),
      error: danger,
      onError: on(danger),
      errorContainer: fill(danger),
      onErrorContainer: on(fill(danger)),
    ),
    extensions: [
      ...own.extensions.values,
      ServerTones(success: pick('success'), warning: pick('warning')),
    ],
  );
}
