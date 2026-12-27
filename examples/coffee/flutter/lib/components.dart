import 'package:material_ui/material_ui.dart';

// Ordinary widgets. None of them knows about the server.

Gradient _gradient(Color color) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color.lerp(color, Colors.white, 0.25)!, color],
);

class DrinkCard extends StatelessWidget {
  const DrinkCard({
    super.key,
    required this.name,
    required this.note,
    required this.price,
    required this.color,
    required this.isFavorite,
  });

  final String name;
  final String note;
  final String price;
  final Color color;
  final bool isFavorite;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 16,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(gradient: _gradient(color), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.local_cafe, color: Colors.white),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    spacing: 6,
                    children: [
                      Flexible(child: Text(name, style: textTheme.titleMedium)),
                      if (isFavorite)
                        const Icon(Icons.favorite, size: 16, color: Colors.pink, semanticLabel: 'Favorite'),
                    ],
                  ),
                  Text(note, style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Text(price, style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class DrinkHero extends StatelessWidget {
  const DrinkHero({super.key, required this.color, required this.price});
  final Color color;
  final String price;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Container(
      height: 180,
      decoration: BoxDecoration(gradient: _gradient(color)),
      child: Stack(
        children: [
          const Center(child: Icon(Icons.local_cafe, size: 88, color: Colors.white)),
          PositionedDirectional(
            end: 12,
            bottom: 12,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: colorScheme.surface.withValues(alpha: 0.9),
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(price, style: textTheme.titleMedium),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Animates from one step to the next when the server sends a new `step`.
class OrderProgress extends StatelessWidget {
  const OrderProgress({super.key, required this.step, required this.label});
  final int step;
  final String label;

  static const _icons = [Icons.check, Icons.local_cafe, Icons.notifications, Icons.thumb_up];
  static const _duration = Duration(milliseconds: 400);

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    Color fill(int index) => index <= step ? colorScheme.primary : colorScheme.surfaceContainerHighest;
    return Semantics(
      label: 'Order status',
      value: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          spacing: 16,
          children: [
            Row(
              spacing: 6,
              children: [
                for (final (index, icon) in _icons.indexed) ...[
                  if (index > 0)
                    Expanded(
                      child: AnimatedContainer(
                        duration: _duration,
                        height: 4,
                        decoration: ShapeDecoration(color: fill(index), shape: const StadiumBorder()),
                      ),
                    ),
                  AnimatedContainer(
                    duration: _duration,
                    width: index == step ? 42 : 34,
                    height: index == step ? 42 : 34,
                    decoration: ShapeDecoration(color: fill(index), shape: const CircleBorder()),
                    child: Icon(
                      icon,
                      size: 18,
                      color: index <= step ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            AnimatedSwitcher(
              duration: _duration,
              child: Text(label, key: ValueKey(label), style: textTheme.titleLarge),
            ),
          ],
        ),
      ),
    );
  }
}

/// A custom input. Its value is submitted with the form, like a built-in one.
class CupSizePicker extends StatelessWidget {
  const CupSizePicker({super.key, required this.size, required this.onSelect});
  final String size;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        spacing: 10,
        children: [
          for (final (value, label, height) in const [
            ('s', 'Small', 24.0),
            ('m', 'Medium', 32.0),
            ('l', 'Large', 40.0),
          ])
            Expanded(
              child: Semantics(
                selected: value == size,
                inMutuallyExclusiveGroup: true,
                button: true,
                child: Material(
                  color: value == size ? colorScheme.primaryContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelect(value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        spacing: 6,
                        children: [
                          SizedBox(
                            height: 40,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Icon(
                                Icons.local_cafe,
                                size: height,
                                color: value == size
                                    ? colorScheme.onPrimaryContainer
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Text(label, style: textTheme.labelLarge),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
