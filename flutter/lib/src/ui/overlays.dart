import 'package:material_ui/material_ui.dart' hide Element;

import '../core/overlays.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'registry.dart';

const _barHeight = 4.0;

/// The badges on an `image`. They are part of it: it has the taps, and a screen reader reads them with it.
class CornerBadges extends StatelessWidget {
  const CornerBadges(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => _OnPicture(
    child: Padding(
      padding: EdgeInsets.fromLTRB(8, 8, 8, progressBarOf(node.element) == null ? 8 : 8 + _barHeight),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final corner in corners)
            if (badgesIn(corner, node.element) case final badges when badges.isNotEmpty)
              Align(
                alignment: AlignmentDirectional(
                  corner.endsWith('leading') ? -1 : 1,
                  corner.startsWith('top') ? -1 : 1,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [for (final badge in buildElements(badges, node.screen)) Flexible(child: badge)],
                ),
              ),
        ],
      ),
    ),
  );
}

class PictureProgress extends StatelessWidget {
  const PictureProgress(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => switch (progressBarOf(node.element)) {
    final bar? => Align(
      alignment: Alignment.bottomCenter,
      child: _OnPicture(child: ElementView(bar, node.screen)),
    ),
    null => const SizedBox.shrink(),
  };
}

/// Around what is on top of a picture, and so must be readable on any color.
class _OnPicture extends StatelessWidget {
  const _OnPicture({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => _PictureScope(
    child: RowScope(
      isRow: false,
      child: IgnorePointer(child: ExcludeSemantics(child: child)),
    ),
  );
}

class _PictureScope extends InheritedWidget {
  const _PictureScope({required super.child});

  static bool isIn(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PictureScope>() != null;

  @override
  bool updateShouldNotify(_PictureScope old) => false;
}

class BadgeView extends StatelessWidget {
  const BadgeView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final isOnPicture = _PictureScope.isIn(context);
    final tone = toneOf(context, node);
    final Color text, ground;
    if (isOnPicture) {
      text = tone == null ? Colors.white : contrastOf(tone);
      ground = tone ?? Colors.black.withValues(alpha: 0.72);
    } else {
      text = tone ?? Theme.of(context).colorScheme.onSurfaceVariant;
      ground = text.withValues(alpha: 0.15);
    }
    return DecoratedBox(
      decoration: ShapeDecoration(color: ground, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          node.text,
          maxLines: isOnPicture ? 1 : null,
          overflow: isOnPicture ? TextOverflow.ellipsis : null,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: text),
        ),
      ),
    );
  }
}

class ProgressComponent extends StatelessWidget {
  const ProgressComponent(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final value = progressValueOf(node.element);
    if (value == null) return const CircularProgressIndicator.adaptive();
    if (!_PictureScope.isIn(context)) return LinearProgressIndicator(value: value);
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: double.infinity,
      height: _barHeight,
      child: ColoredBox(
        color: contrastOf(color),
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: value,
          child: ColoredBox(color: color),
        ),
      ),
    );
  }
}

/// Black or white, whichever can be read on a color. The contrast is always over 4.5 to 1.
Color contrastOf(Color color) => color.computeLuminance() > 0.179 ? Colors.black : Colors.white;
