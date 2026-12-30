import 'package:material_ui/material_ui.dart' hide Element;

import 'avatar_view.dart';
import 'buttons.dart';
import 'card_view.dart';
import 'element_view.dart';
import 'image_view.dart';
import 'inline_text.dart';
import 'inputs.dart';
import 'list_view.dart';
import 'registry.dart';

const rowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 10);

void registerCore(Registry registry) {
  registry
    // Layout
    ..component(
      'column',
      (context, node) => Padding(
        padding: EdgeInsets.all(node.number('padding') ?? 0),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            spacing: node.number('spacing') ?? 8,
            crossAxisAlignment: switch (node.string('align')) {
              'center' => CrossAxisAlignment.center,
              'trailing' => CrossAxisAlignment.end,
              _ => CrossAxisAlignment.start,
            },
            children: [
              for (final child in node.children)
                TextAlignScope(
                  switch (node.string('align')) {
                    'center' => TextAlign.center,
                    'trailing' => TextAlign.end,
                    _ => TextAlign.start,
                  },
                  key: child.key,
                  child: child,
                ),
            ],
          ),
        ),
      ),
    )
    ..component(
      'row',
      (context, node) => _padRow(
        context,
        node.boolean('wrap')
            ? WrappingRow(node)
            : Row(
                spacing: node.number('spacing') ?? 8,
                crossAxisAlignment: switch (node.string('align')) {
                  'top' => CrossAxisAlignment.start,
                  'bottom' => CrossAxisAlignment.end,
                  _ => CrossAxisAlignment.center,
                },
                children: [
                  for (final (key, child) in keyed(node.element.children))
                    if (child.tag == 'spacer')
                      const Spacer()
                    else
                      Flexible(
                        key: ValueKey(key),
                        child: RowScope(isRow: false, child: ElementView(child, node.screen)),
                      ),
                ],
              ),
      ),
    )
    ..component('list', (context, node) => ListComponent(node))
    ..component('section', (context, node) {
      final text = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (node.string('header') case final header?) Text(header, style: text.titleSmall),
          for (final child in node.children) TextAlignScope(TextAlign.start, key: child.key, child: child),
          if (node.string('footer') case final footer?) Text(footer, style: text.bodySmall),
        ],
      );
    })
    ..component('card', (context, node) => CardView(node))
    ..component('spacer', (context, node) => const SizedBox.square(dimension: 8))
    ..component('divider', (context, node) => const Divider(height: 1))
    // Content
    ..component('text', (context, node) => _Text(node))
    ..component(
      'icon',
      (context, node) => Icon(
        node.icon('name'),
        size: switch (node.string('size')) {
          'small' => 16,
          'large' => 56,
          _ => 24,
        },
        color: toneOf(context, node) ?? Theme.of(context).colorScheme.onSurface,
      ),
    )
    ..component('image', (context, node) => ImageView(node))
    ..component('avatar', (context, node) => AvatarView(node))
    ..component('avatar-stack', (context, node) => AvatarStackView(node))
    ..component('item', (context, node) => _Item(node))
    ..component('badge', (context, node) {
      final color = toneOf(context, node) ?? Theme.of(context).colorScheme.onSurfaceVariant;
      return DecoratedBox(
        decoration: ShapeDecoration(color: color.withValues(alpha: 0.15), shape: const StadiumBorder()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Text(node.text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
        ),
      );
    })
    ..component('chip', handlesTaps: true, (context, node) => ChipView(node))
    ..component('banner', (context, node) => BannerView(node))
    ..component('progress', (context, node) {
      final value = node.number('value');
      return value == null
          ? const CircularProgressIndicator.adaptive()
          : LinearProgressIndicator(value: value.clamp(0, 1));
    })
    ..component('empty', (context, node) => _Empty(node))
    // Actions
    ..component('button', handlesTaps: true, (context, node) {
      // In a list, a button is a row like any other.
      final isPrimaryRow = node.string('style') == 'primary' && RowScope.isRow(context);
      return Padding(padding: EdgeInsets.all(isPrimaryRow ? 16 : 0), child: ButtonView(node));
    })
    ..component(
      'menu',
      handlesTaps: true,
      (context, node) => OverflowMenu(node.label, node.icon('icon') ?? Icons.adaptive.more, [
        for (final item in node.element.children) node.at(item),
      ]),
    )
    // Input
    ..component(
      'form',
      (context, node) => fillsScreen(node.element)
          ? FillingColumn(node.element.children, node.screen)
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: node.children),
    )
    ..input('text-field', (context, node) => TextFieldView(node))
    ..input('toggle', initial: (_) => 'false', (context, node) => ToggleView(node))
    ..input(
      'picker',
      initial: (picker) =>
          picker.children.where((child) => child.tag == 'option').firstOrNull?['value'] ?? '',
      (context, node) => PickerView(node),
    )
    ..input('stepper', initial: (stepper) => stepper['min'] ?? '0', (context, node) => StepperView(node));
}

/// A list gives its rows no padding, and what is inside one gives itself none.
Widget _padRow(BuildContext context, Widget child) =>
    Padding(padding: RowScope.isRow(context) ? rowPadding : EdgeInsets.zero, child: child);

/// The color of an element's `tone`.
Color? toneOf(BuildContext context, Node node) {
  final ThemeData(:colorScheme, :brightness) = Theme.of(context);
  final isDark = brightness == Brightness.dark;
  return switch (node.string('tone')) {
    'accent' => colorScheme.primary,
    'secondary' => colorScheme.onSurfaceVariant,
    'success' => isDark ? Colors.green.shade300 : Colors.green.shade800,
    'warning' => isDark ? Colors.orange.shade300 : Colors.orange.shade900,
    'danger' => colorScheme.error,
    _ => null,
  };
}

class _Text extends StatelessWidget {
  const _Text(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final style = switch (node.string('style')) {
      'title' => textTheme.headlineSmall,
      'headline' => textTheme.titleMedium,
      'subheadline' => textTheme.bodyMedium,
      'caption' => textTheme.bodySmall,
      _ => textTheme.bodyLarge,
    };
    // In a list, text needs the padding of a row. Elsewhere its container spaces it.
    return Padding(
      padding: RowScope.isRow(context) ? rowPadding : EdgeInsets.zero,
      child: InlineText(
        node,
        align: TextAlignScope.of(context),
        style: style?.copyWith(
          color: toneOf(context, node) ?? colorScheme.onSurface,
          fontWeight: switch (node.string('weight')) {
            'semibold' => FontWeight.w600,
            'bold' => FontWeight.bold,
            _ => null,
          },
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final muted = textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant);
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: rowPadding,
          child: Row(
            spacing: 16,
            children: [
              if (node.icon('icon') case final icon?) Icon(icon, color: colorScheme.primary),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(node.string('title') ?? '', style: textTheme.bodyLarge),
                    if (node.string('subtitle') case final subtitle?) Text(subtitle, style: muted),
                  ],
                ),
              ),
              if (node.isBusy)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              else if (node.string('detail') case final detail?)
                Text(detail, style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          if (node.icon('icon') case final icon?) Icon(icon, size: 48, color: colorScheme.onSurfaceVariant),
          Text(node.string('title') ?? '', style: textTheme.titleLarge, textAlign: TextAlign.center),
          if (node.string('message') case final message?)
            Text(
              message,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
    return LayoutBuilder(
      // Scrolls when it fills a screen, so that pulling to refresh works.
      builder: (context, constraints) => constraints.hasBoundedHeight
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [SliverFillRemaining(hasScrollBody: false, child: content)],
            )
          : content,
    );
  }
}
