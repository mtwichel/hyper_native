import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/overlays.dart';
import 'overlays.dart';
import 'registry.dart';

class ImageView extends StatelessWidget {
  const ImageView(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    final label = pictureLabelOf(node.element);
    final isCircle = node.string('shape') == 'circle';
    final ratio = isCircle ? 1.0 : node.number('ratio') ?? 1;
    // An image that already does something can't also open.
    final isZoomable = node.boolean('zoom') && !node.element.isTappable;
    final picture = AspectRatio(
      aspectRatio: ratio > 0 ? ratio : 1,
      child: ClipRRect(
        borderRadius: switch (node.string('shape')) {
          'circle' => BorderRadius.circular(9999),
          'rounded' => BorderRadius.circular(12),
          _ => BorderRadius.zero,
        },
        child: _withProgress(
          RemoteImage(
            node.url('src'),
            fit: node.string('fit') == 'contain' ? BoxFit.contain : BoxFit.cover,
            label: isZoomable ? null : label,
            placeholder: (context, {required hasFailed}) => _Placeholder(hasFailed: hasFailed, label: label),
            picture: !isZoomable
                ? null
                : (context, picture) => Semantics(
                    button: true,
                    image: true,
                    label: label ?? 'Image',
                    onTapHint: 'open full screen',
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        picture,
                        Material(
                          type: MaterialType.transparency,
                          child: InkWell(onTap: () => _open(context, node.url('src')!, label)),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
    if (corners.every((corner) => badgesIn(corner, node.element).isEmpty)) return picture;
    // Not in the picture, since a circle would cut them off.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        picture,
        Positioned.fill(child: CornerBadges(node)),
      ],
    );
  }

  Widget _withProgress(Widget picture) => progressBarOf(node.element) == null
      ? picture
      : Stack(fit: StackFit.expand, children: [picture, PictureProgress(node)]);

  static void _open(BuildContext context, Uri url, String? label) => showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (context) => Dialog.fullscreen(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Zoom(
            child: Image.network('$url', fit: BoxFit.contain, semanticLabel: label ?? 'Image'),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filledTonal(
                  onPressed: () => Navigator.pop(context),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// An image from [url], such as from [Node.url]. It loads apart from the app's own requests, so it carries
/// no cookie or token. [label] is read aloud.
class RemoteImage extends StatelessWidget {
  const RemoteImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.label,
    required this.placeholder,
    this.picture,
  });
  final Uri? url;
  final BoxFit fit;
  final String? label;

  /// Shows while there is no picture.
  final Widget Function(BuildContext context, {required bool hasFailed}) placeholder;

  /// Goes around the picture once it is there.
  final Widget Function(BuildContext context, Widget picture)? picture;

  @override
  Widget build(BuildContext context) => url == null
      ? placeholder(context, hasFailed: true)
      : Image.network(
          '$url',
          fit: fit,
          semanticLabel: label,
          excludeFromSemantics: label == null,
          frameBuilder: (context, child, frame, _) =>
              frame == null ? placeholder(context, hasFailed: false) : picture?.call(context, child) ?? child,
          errorBuilder: (context, _, _) => placeholder(context, hasFailed: true),
        );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.hasFailed, this.label});
  final bool hasFailed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      image: label != null,
      // While it loads, the image around this says it.
      label: hasFailed ? label : null,
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: hasFailed ? Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant) : null,
      ),
    );
  }
}

/// Pinching, dragging and double taps.
class _Zoom extends StatefulWidget {
  const _Zoom({required this.child});
  final Widget child;

  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> {
  final _transform = TransformationController();
  Offset _tapped = Offset.zero;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggle() {
    const scale = 2.5;
    _transform.value = _transform.value.getMaxScaleOnAxis() > 1
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(_tapped.dx * (1 - scale), _tapped.dy * (1 - scale), 0, 1)
            ..scaleByDouble(scale, scale, scale, 1));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (details) => _tapped = details.localPosition,
    onDoubleTap: _toggle,
    child: InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 5,
      child: widget.child,
    ),
  );
}
