import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/codes.dart';
import 'registry.dart';
import 'warning.dart';

/// A QR code or a barcode, always dark on light, since many scanners can't read it the other way.
class CodeImageView extends StatefulWidget {
  const CodeImageView(this.node, {super.key});
  final Node node;

  @override
  State<CodeImageView> createState() => _CodeImageViewState();
}

class _CodeImageViewState extends State<CodeImageView> {
  late String _name;
  late String _value;
  CodeKind? _kind;
  Code? _code;

  @override
  void initState() {
    super.initState();
    _encode();
  }

  @override
  void didUpdateWidget(CodeImageView old) {
    super.didUpdateWidget(old);
    final (name, value) = (_name, _value);
    _read();
    if (name != _name || value != _value) _encode();
  }

  void _read() {
    _name = widget.node.string('kind') ?? 'qr';
    _value = widget.node.string('value') ?? '';
  }

  void _encode() {
    _read();
    _kind = CodeKind.values.where((kind) => kind.value == _name).firstOrNull;
    _code = codeOf(_kind, _value);
    if (_code == null) warn(_message);
  }

  String get _message => "<code-image> can't draw its value as $_name";

  @override
  Widget build(BuildContext context) {
    final (kind, code) = (_kind, _code);
    if (kind == null || code == null) {
      if (!kDebugMode) return const SizedBox.shrink();
      return Text(
        _message,
        style: TextStyle(color: Theme.of(context).colorScheme.error, fontFamily: 'monospace'),
      );
    }
    final isBarcode = kind == CodeKind.code128;
    final label = widget.node.string('label') ?? '';
    final drawing = CustomPaint(
      painter: _CodePainter(code, kind, MediaQuery.devicePixelRatioOf(context)),
      size: Size.infinite,
    );
    return Semantics(
      label: label.isNotEmpty
          ? label
          : isBarcode
          ? widget.node.words.barcode
          : widget.node.words.qrCode,
      image: true,
      excludeSemantics: true,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isBarcode ? 400 : 280),
          child: ColoredBox(
            color: Colors.white,
            child: isBarcode
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SizedBox(height: 80, child: drawing),
                  )
                : AspectRatio(aspectRatio: 1, child: drawing),
          ),
        ),
      ),
    );
  }
}

class _CodePainter extends CustomPainter {
  const _CodePainter(this.code, this.kind, this.scale);
  final Code code;
  final CodeKind kind;
  final double scale;

  /// With whole pixels for each module if there is room, so that it is sharp.
  @override
  void paint(Canvas canvas, Size size) {
    final isBarcode = kind == CodeKind.code128;
    final columns = code.first.length;
    final across = size.width * scale / (columns + kind.quiet * 2);
    final down = size.height * scale / (code.length + kind.quiet * 2);
    final pixels = isBarcode || across < down ? across : down;
    final unit = (pixels >= 1 ? pixels.floorToDouble() : pixels) / scale;
    double start(double length, int count) => ((length - count * unit) / 2 * scale).roundToDouble() / scale;
    final left = start(size.width, columns);
    final top = isBarcode ? 0.0 : start(size.height, code.length);
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final bar in barsOf(code)) {
      canvas.drawRect(
        Rect.fromLTWH(
          left + bar.x * unit,
          top + bar.y * unit,
          bar.width * unit,
          isBarcode ? size.height : unit,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.code != code || old.kind != kind || old.scale != scale;
}
