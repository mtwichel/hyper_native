import 'package:material_ui/material_ui.dart' hide Element;

import '../core/open_sections.dart';
import '../core/slot.dart';
import 'avatar_view.dart';
import 'buttons.dart';
import 'card_view.dart';
import 'carousel_view.dart';
import 'date_field.dart';
import 'file_field.dart';
import 'element_view.dart';
import 'empty_view.dart';
import 'grid_view.dart';
import 'image_view.dart';
import 'inline_text.dart';
import 'inputs.dart';
import 'item.dart';
import 'list_view.dart';
import 'multi_picker.dart';
import 'registry.dart';
import 'section_header.dart';
import 'server_colors.dart';

const rowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 10);

void registerCore(Registry registry) {
  registry
    // Layout
    ..component(
      'column',
      (context, node) => Padding(
        padding: EdgeInsets.all(node.number('padding') ?? 0),
        child: SizedBox(
          width: isCompact(context) ? null : double.infinity,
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
                        // These have one size. The others share what is left.
                        flex: const {'avatar', 'avatar-stack', 'icon'}.contains(child.tag) ? 0 : 1,
                        child: RowScope(isRow: false, child: ElementView(child, node.screen)),
                      ),
                ],
              ),
      ),
    )
    // Those in a place where they can scroll are drawn by the screen.
    ..component('list', (context, node) => MisplacedList(node))
    ..component('grid', (context, node) => MisplacedGrid(node))
    ..component('section', (context, node) {
      final text = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (isCollapsible(node.element))
            SectionHeader(node.element, node.screen, style: text.titleSmall)
          else if (node.string('header') case final header?)
            Text(header, style: text.titleSmall),
          if (node.screen.sections.isOpen(node.element)) ...[
            for (final child in node.children) TextAlignScope(TextAlign.start, key: child.key, child: child),
            if (node.string('footer') case final footer?) Text(footer, style: text.bodySmall),
          ],
        ],
      );
    })
    // Whatever draws elements puts what is in a slot in its place.
    ..component('slot', (context, node) => Column(children: node.children))
    ..component('card', (context, node) => CardView(node))
    ..component('carousel', (context, node) => CarouselRow(node))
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
    ..component('item', (context, node) => ItemComponent(node))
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
    ..component('empty', (context, node) => EmptyView(node))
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
        for (final item in drawn(node.element.children)) node.at(item),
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
    ..input('text-area', (context, node) => TextFieldView(node, isArea: true))
    ..input('date-field', (context, node) => DateFieldView(node))
    ..input('file-field', (context, node) => FileFieldView(node))
    ..input('toggle', initial: (_) => 'false', (context, node) => ToggleView(node))
    ..input(
      'picker',
      initial: (picker) =>
          picker.children.where((child) => child.tag == 'option').firstOrNull?['value'] ?? '',
      (context, node) => PickerView(node),
    )
    ..input('multi-picker', (context, node) => MultiPickerView(node))
    ..input('stepper', initial: (stepper) => stepper['min'] ?? '0', (context, node) => StepperView(node));
}

/// A list gives its rows no padding, and what is inside one gives itself none.
Widget _padRow(BuildContext context, Widget child) =>
    Padding(padding: RowScope.isRow(context) ? rowPadding : EdgeInsets.zero, child: child);

/// The color of an element's `tone`.
Color? toneOf(BuildContext context, Node node) {
  final ThemeData(:colorScheme, :brightness) = Theme.of(context);
  final isDark = brightness == Brightness.dark;
  final tones = Theme.of(context).extension<ServerTones>();
  return switch (node.string('tone')) {
    'accent' => colorScheme.primary,
    'secondary' => colorScheme.onSurfaceVariant,
    'success' => tones?.success ?? (isDark ? Colors.green.shade300 : Colors.green.shade800),
    'warning' => tones?.warning ?? (isDark ? Colors.orange.shade300 : Colors.orange.shade900),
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
    final isQuote = node.string('style') == 'quote';
    final color = toneOf(context, node) ?? (isQuote ? colorScheme.onSurfaceVariant : colorScheme.onSurface);
    final words = InlineText(
      node,
      align: TextAlignScope.of(context),
      style: style?.copyWith(
        color: color,
        fontWeight: switch (node.string('weight')) {
          'semibold' => FontWeight.w600,
          'bold' => FontWeight.bold,
          _ => null,
        },
      ),
    );
    // In a list, text needs the padding of a row. Elsewhere its container spaces it.
    return Padding(
      padding: RowScope.isRow(context) ? rowPadding : EdgeInsets.zero,
      child: isQuote
          ? Container(
              padding: const EdgeInsetsDirectional.only(start: 11),
              decoration: BoxDecoration(
                border: BorderDirectional(start: BorderSide(width: 3, color: color.withValues(alpha: 0.5))),
              ),
              child: words,
            )
          : words,
    );
  }
}
