import 'package:material_ui/material_ui.dart' hide Element;

import '../core/cache_storage.dart';
import '../core/element.dart' show ProtocolException;
import '../core/hyper_app.dart';
import '../core/screen_cache.dart';
import '../core/sent_requests.dart';
import '../core/words.dart';
import 'element_view.dart';
import 'registry.dart';
import 'screen_view.dart';

/// Draws a piece of markup with your components, without a server. For widget previews and tests.
///
/// Its look is the theme around it, as for a `HyperView`. The [markup] is one or more elements, or a whole `<screen>`,
/// which a `list` needs. Its controls work, but nothing is sent, no screen opens, and a `confirm` counts as agreed to.
class HyperPreview extends StatefulWidget {
  const HyperPreview(
    this.markup, {
    super.key,
    required this.registry,
    this.sent,
    this.words = const HyperWords(),
  });

  final String markup;
  final Registry registry;

  /// Gets what would have been sent.
  final SentRequests? sent;
  final HyperWords words;

  @override
  State<HyperPreview> createState() => _HyperPreviewState();
}

class _HyperPreviewState extends State<HyperPreview> {
  late HyperApp _app;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HyperPreview old) {
    super.didUpdateWidget(old);
    _app.words = widget.words;
    if (old.markup == widget.markup && old.registry == widget.registry && old.sent == widget.sent) return;
    _app.dispose();
    _load();
  }

  @override
  void dispose() {
    _app.dispose();
    super.dispose();
  }

  void _load() {
    _app = HyperApp(
      home: Uri.parse('https://preview.invalid/'),
      transport: NoServer(widget.sent ?? SentRequests()),
      inputs: widget.registry.inputs,
      catalogs: widget.registry.catalogs,
      cache: ScreenCache(NoStorage()),
      isPreview: true,
      words: widget.words,
    );
    _error = null;
    try {
      _app.preview(widget.markup);
    } on ProtocolException catch (error) {
      _error = error.message;
    }
  }

  @override
  Widget build(BuildContext context) => HyperScope(
    app: _app,
    registry: widget.registry,
    words: widget.words,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: switch (_app.single) {
        final layer? when widget.markup.trimLeft().startsWith('<screen') => ScreenView(
          layer.root,
          layer,
          key: ObjectKey(layer),
        ),
        final layer? => ListenableBuilder(
          listenable: layer.root,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: buildElements(layer.root.content?.children ?? const [], layer.root),
          ),
        ),
        null => Text(_error ?? '', style: TextStyle(color: Theme.of(context).colorScheme.error)),
      },
    ),
  );
}
