import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Element;

/// Black or white, whichever is easier to read on [color].
Color readableOn(Color color) => color.computeLuminance() > 0.179 ? Colors.black : Colors.white;

/// The color of a bar and of what is on it, once the theme of the app or the server has one.
class BarColors extends ThemeExtension<BarColors> {
  const BarColors(this.bar, this.onBar);

  final Color bar;
  final Color onBar;

  static BarColors? of(BuildContext context) => Theme.of(context).extension<BarColors>();

  @override
  BarColors copyWith({Color? bar, Color? onBar}) => BarColors(bar ?? this.bar, onBar ?? this.onBar);

  @override
  BarColors lerp(BarColors? other, double t) =>
      BarColors(Color.lerp(bar, other?.bar, t) ?? bar, Color.lerp(onBar, other?.onBar, t) ?? onBar);

  @override
  bool operator ==(Object other) => other is BarColors && other.bar == bar && other.onBar == onBar;

  @override
  int get hashCode => Object.hash(bar, onBar);
}

/// The app's [own] theme, with bars that can be read. [bar] and [onBar] are the server's.
ThemeData mergeBars(ThemeData own, {Color? bar, Color? onBar}) {
  final AppBarThemeData(:backgroundColor, :foregroundColor, :titleTextStyle) = own.appBarTheme;
  final isSent = bar != null || onBar != null;
  final color = bar ?? backgroundColor;
  // What the app has goes with its own bar.
  final content = onBar ?? (bar == null ? foregroundColor ?? titleTextStyle?.color : null);

  var theme = own;
  if (color != null || isSent) {
    final colors = BarColors(
      color ?? own.colorScheme.surfaceContainerLow,
      content ?? readableOn(color ?? own.colorScheme.surfaceContainerLow),
    );
    theme = own.copyWith(extensions: [...own.extensions.values, colors]);
    if (isSent) theme = _paint(theme, colors, isBarSent: bar != null);
  }
  if (isSent) return theme;
  // Material's own colors for the tabs are made for its own bar.
  bool isUnreadable(Color? behind) => behind != null && !_canBeRead(own.colorScheme.onSurfaceVariant, behind);
  final tabs = theme.navigationBarTheme.backgroundColor;
  final rail = theme.navigationRailTheme.backgroundColor;
  if (!isUnreadable(tabs) && !isUnreadable(rail)) return theme;
  return theme.copyWith(
    navigationBarTheme: isUnreadable(tabs) ? _tabs(theme, tabs, readableOn(tabs!), isSent: false) : null,
    navigationRailTheme: isUnreadable(rail) ? _rail(theme, rail, readableOn(rail!), isSent: false) : null,
  );
}

/// Puts the server's colors in place of any that the app has for a bar.
ThemeData _paint(ThemeData own, BarColors colors, {required bool isBarSent}) {
  final BarColors(:bar, :onBar) = colors;
  final top = own.appBarTheme;
  final behind = isBarSent ? bar : own.navigationBarTheme.backgroundColor;
  return own.copyWith(
    appBarTheme: top.copyWith(
      backgroundColor: isBarSent ? bar : null,
      foregroundColor: onBar,
      iconTheme: top.iconTheme?.copyWith(color: onBar),
      actionsIconTheme: top.actionsIconTheme?.copyWith(color: onBar),
      titleTextStyle: top.titleTextStyle?.copyWith(color: onBar),
      systemOverlayStyle: top.systemOverlayStyle == null
          ? null
          : (readableOn(bar) == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark),
    ),
    navigationBarTheme: _tabs(own, behind, onBar, isSent: true),
    navigationRailTheme: _rail(
      own,
      isBarSent ? bar : own.navigationRailTheme.backgroundColor,
      onBar,
      isSent: true,
    ),
    bottomAppBarTheme: isBarSent ? own.bottomAppBarTheme.copyWith(color: bar) : null,
  );
}

NavigationBarThemeData _tabs(ThemeData own, Color? bar, Color onBar, {required bool isSent}) {
  final tabs = own.navigationBarTheme;
  final label = own.textTheme.labelMedium?.copyWith(color: onBar);
  final icons = WidgetStateProperty.resolveWith(
    (states) =>
        IconThemeData(size: 24, color: states.contains(WidgetState.selected) ? readableOn(onBar) : onBar),
  );
  return tabs.copyWith(
    backgroundColor: bar,
    indicatorColor: (isSent ? null : tabs.indicatorColor) ?? onBar,
    iconTheme: (isSent ? null : tabs.iconTheme) ?? icons,
    labelTextStyle: (isSent ? null : tabs.labelTextStyle) ?? WidgetStatePropertyAll(label),
  );
}

/// The same for the tabs at the side of a large window.
NavigationRailThemeData _rail(ThemeData own, Color? bar, Color onBar, {required bool isSent}) {
  final rail = own.navigationRailTheme;
  final label = own.textTheme.labelMedium?.copyWith(color: onBar);
  return rail.copyWith(
    backgroundColor: bar,
    indicatorColor: (isSent ? null : rail.indicatorColor) ?? onBar,
    selectedIconTheme:
        (isSent ? null : rail.selectedIconTheme) ?? IconThemeData(size: 24, color: readableOn(onBar)),
    unselectedIconTheme: (isSent ? null : rail.unselectedIconTheme) ?? IconThemeData(size: 24, color: onBar),
    selectedLabelTextStyle: (isSent ? null : rail.selectedLabelTextStyle) ?? label,
    unselectedLabelTextStyle: (isSent ? null : rail.unselectedLabelTextStyle) ?? label,
  );
}

bool _canBeRead(Color text, Color behind) {
  final (a, b) = (text.computeLuminance(), behind.computeLuminance());
  return (a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05)) >= 4.5;
}

/// Draws a button of a bar in the color that goes with it. What it opens keeps the colors of the page.
class BarButton extends StatelessWidget {
  const BarButton({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onBar = BarColors.of(context)?.onBar;
    if (onBar == null) return child;
    final off = onBar.withValues(alpha: 0.5);
    return TextButtonTheme(
      data: TextButtonThemeData(
        // Keeps what is behind a button on a picture.
        style: TextButton.styleFrom(
          foregroundColor: onBar,
          disabledForegroundColor: off,
        ).merge(TextButtonTheme.of(context).style),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: onBar,
            disabledForegroundColor: off,
          ).merge(IconButtonTheme.of(context).style),
        ),
        child: child,
      ),
    );
  }
}

/// Draws anything else that is on a bar in its colors.
class OnBar extends StatelessWidget {
  const OnBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = BarColors.of(context);
    if (colors == null) return child;
    final BarColors(:bar, :onBar) = colors;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: onBar,
          onPrimary: readableOn(onBar),
          secondaryContainer: onBar,
          onSecondaryContainer: readableOn(onBar),
          onSurface: onBar,
          onSurfaceVariant: onBar,
          surface: bar,
          surfaceContainerLowest: bar,
          surfaceContainerLow: bar,
          surfaceContainer: bar,
          surfaceContainerHigh: bar,
          surfaceContainerHighest: bar,
        ),
      ),
      child: child,
    );
  }
}
