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
    final image = pictureOf(node);
    final fit = node.string('fit') == 'contain' ? BoxFit.contain : BoxFit.cover;
    final standIn = node.image('fallback-asset');
    final picture = AspectRatio(
      aspectRatio: ratio > 0 ? ratio : 1,
      child: ClipRRect(
        borderRadius: switch (node.string('shape')) {
          'circle' => BorderRadius.circular(9999),
          'rounded' => BorderRadius.circular(12),
          _ => BorderRadius.zero,
        },
        child: _withProgress(
          Picture(
            image,
            fit: fit,
            label: isZoomable ? null : label,
            placeholder: (context, {required hasFailed}) => _Placeholder(
              hasFailed: hasFailed,
              label: label,
              icon: node.icon('fallback-icon'),
              picture: standIn,
              fit: fit,
            ),
            picture: !isZoomable
                ? null
                : (context, picture) => Semantics(
                    button: true,
                    image: true,
                    label: label ?? node.words.image,
                    onTapHint: node.words.openFullScreen,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        picture,
                        Material(
                          type: MaterialType.transparency,
                          child: InkWell(onTap: () => _open(context, image!, label ?? node.words.image)),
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

  static void _open(BuildContext context, ImageProvider image, String label) => showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (context) => Dialog.fullscreen(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Zoom(
            child: Image(image: image, fit: BoxFit.contain, semanticLabel: label),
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
  Widget build(BuildContext context) => Picture(
    url == null ? null : NetworkImage('$url'),
    fit: fit,
    label: label,
    placeholder: placeholder,
    picture: picture,
  );
}

/// The built-in picture that an element names, or else the one at its address.
ImageProvider? pictureOf(Node node) =>
    node.image('asset') ??
    switch (node.url('src')) {
      final url? => NetworkImage('$url'),
      null => null,
    };

/// The same as [RemoteImage], from anywhere.
class Picture extends StatelessWidget {
  const Picture(
    this.image, {
    super.key,
    this.fit = BoxFit.cover,
    this.label,
    required this.placeholder,
    this.picture,
  });
  final ImageProvider? image;
  final BoxFit fit;
  final String? label;
  final Widget Function(BuildContext context, {required bool hasFailed}) placeholder;
  final Widget Function(BuildContext context, Widget picture)? picture;

  @override
  Widget build(BuildContext context) => image == null
      ? placeholder(context, hasFailed: true)
      : Image(
          image: image!,
          fit: fit,
          semanticLabel: label,
          excludeFromSemantics: label == null,
          frameBuilder: (context, child, frame, _) =>
              frame == null ? placeholder(context, hasFailed: false) : picture?.call(context, child) ?? child,
          errorBuilder: (context, _, _) => placeholder(context, hasFailed: true),
        );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.hasFailed, this.label, this.icon, this.picture, required this.fit});
  final bool hasFailed;
  final String? label;

  /// What to show when it has failed: the picture, or else the icon.
  final IconData? icon;
  final ImageProvider? picture;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final symbol = Icon(icon ?? Icons.broken_image_outlined, color: scheme.onSurfaceVariant);
    return Semantics(
      image: label != null,
      // While it loads, the image around this says it.
      label: hasFailed ? label : null,
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: !hasFailed
            ? null
            : picture == null
            ? symbol
            : Image(
                image: picture!,
                fit: fit,
                excludeFromSemantics: true,
                errorBuilder: (context, _, _) => symbol,
              ),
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
