import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import 'buttons.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'list_view.dart';
import 'registry.dart';

class WrappingRow extends StatelessWidget {
  const WrappingRow(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => RowScope(
    isRow: false,
    child: Wrap(
      spacing: node.number('spacing') ?? 8,
      runSpacing: node.number('spacing') ?? 8,
      crossAxisAlignment: switch (node.string('align')) {
        'top' => WrapCrossAlignment.start,
        'bottom' => WrapCrossAlignment.end,
        _ => WrapCrossAlignment.center,
      },
      children: buildElements([
        for (final child in node.element.children)
          if (child.tag != 'spacer') child,
      ], node.screen),
    ),
  );
}

const cardRadius = BorderRadius.all(Radius.circular(16));
const bannerRadius = BorderRadius.all(Radius.circular(12));

class CardView extends StatelessWidget {
  const CardView(this.node, {super.key});
  final Node node;

  @override
  // Ink, so that a tap shows on top of the color.
  Widget build(BuildContext context) => Ink(
    width: double.infinity,
    padding: EdgeInsets.all(node.number('padding') ?? 16),
    decoration: BoxDecoration(color: rowColor(context), borderRadius: cardRadius),
    child: TextAlignScope(
      TextAlign.start,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: node.number('spacing') ?? 8,
        children: node.children,
      ),
    ),
  );
}

/// Handles its own taps, so that they are as round as it is.
class ChipView extends StatelessWidget {
  const ChipView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final tone = toneOf(context, node);
    final color = tone ?? colorScheme.onSurface;
    final isTappable = node.element.isTappable;
    return RawChip(
      label: Text(node.text),
      avatar: switch (node.icon('icon')) {
        final icon? => Icon(icon, size: 18, color: color),
        null => null,
      },
      tapEnabled: isTappable,
      isEnabled: node.isEnabled,
      onPressed: isTappable && node.isEnabled ? node.perform : null,
      labelStyle: textTheme.labelLarge?.copyWith(color: color),
      backgroundColor: (tone ?? colorScheme.onSurfaceVariant).withValues(alpha: 0.15),
      side: BorderSide.none,
      shape: const StadiumBorder(),
      materialTapTargetSize: isTappable ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
    );
  }
}

/// The words keep the usual color, since a tone is hard to read on itself.
class BannerView extends StatelessWidget {
  const BannerView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final tone = toneOf(context, node) ?? colorScheme.onSurfaceVariant;
    return Ink(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: tone.withValues(alpha: 0.15), borderRadius: bannerRadius),
      child: TextAlignScope(
        TextAlign.start,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                if (node.icon('icon') case final icon?) Icon(icon, color: tone),
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        if (node.string('title') case final title?) Text(title, style: textTheme.titleMedium),
                        if (node.string('message') case final message?)
                          Text(message, style: textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (node.children.isNotEmpty) Wrap(spacing: 8, children: node.children),
          ],
        ),
      ),
    );
  }
}
