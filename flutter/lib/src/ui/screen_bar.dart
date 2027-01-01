import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'bars.dart';

/// Gives the buttons of a bar something behind them while they are on a picture.
class OnPicture extends StatelessWidget {
  const OnPicture({super.key, required this.isOver, required this.child});
  final bool isOver;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).colorScheme.surface;
    final color = (BarColors.of(context)?.bar ?? page).withValues(alpha: 0.85);
    final style = ButtonStyle(backgroundColor: isOver ? WidgetStatePropertyAll(color) : null);
    return IconButtonTheme(
      data: IconButtonThemeData(style: style),
      child: TextButtonTheme(
        data: TextButtonThemeData(style: style),
        child: child,
      ),
    );
  }
}

/// A bar that is clear says nothing about the color of the status bar.
SystemUiOverlayStyle overlayStyle(BuildContext context) =>
    switch (BarColors.of(context)?.bar) {
      final bar? => ThemeData.estimateBrightnessForColor(bar) == Brightness.dark,
      _ => Theme.of(context).brightness == Brightness.dark,
    }
    ? SystemUiOverlayStyle.light
    : SystemUiOverlayStyle.dark;

/// The top of a screen that may begin with a picture. It says when that has scrolled away, and keeps
/// everything else out from under the status bar.
class PictureEdge extends StatelessWidget {
  const PictureEdge({
    super.key,
    required this.ratio,
    required this.isOver,
    required this.hasBar,
    required this.onChanged,
    required this.child,
  });

  /// The picture's width by its height, or null without a picture.
  final double? ratio;

  /// Whether the picture is still at the top.
  final bool isOver;
  final bool hasBar;
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        final (metrics, ratio) = (notification.metrics, this.ratio);
        if (ratio == null || notification.depth != 0 || metrics.axis != Axis.vertical) return false;
        final now = metrics.pixels < context.size!.width / ratio - top;
        if (now != isOver) onChanged(now);
        return false;
      },
      child: Stack(
        children: [
          SafeArea(top: ratio == null, bottom: false, left: false, right: false, child: child),
          if (ratio != null && !isOver && !hasBar)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top,
              child: ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow),
            ),
        ],
      ),
    );
  }
}
