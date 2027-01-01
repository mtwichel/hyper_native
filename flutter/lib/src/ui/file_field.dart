import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/files.dart';
import 'input_error.dart';
import 'registry.dart';

/// Asks the app's own `pickFile` for a photo or a file. Flutter has no picker itself.
class FileFieldView extends StatelessWidget {
  const FileFieldView(this.node, {super.key});
  final Node node;

  Future<void> _choose(BuildContext context, PickFile pick) async {
    final accept = acceptedTypes(node.string('accept'));
    final hasPhotos =
        accept.isEmpty || accept.any((type) => type.startsWith('image/') || type.startsWith('video/'));
    final source = hasPhotos ? await _askSource(context) : FileSource.files;
    if (source == null) return;
    try {
      if (await pick(source, accept) case final file?) node.pick(file);
    } catch (error) {
      debugPrint('HyperNative: $error');
      node.screen.update(() => node.screen.errorMessage = 'That file could not be opened. Please try again.');
    }
  }

  Future<FileSource?> _askSource(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final place = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    return showMenu(
      context: context,
      position: RelativeRect.fromRect(place, Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: FileSource.photos, child: Text('Photo library')),
        PopupMenuItem(value: FileSource.files, child: Text('Files')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme) = Theme.of(context);
    final pick = HyperScope.of(context).pickFile;
    final value = node.value;
    final text = pick == null && kDebugMode
        ? 'HyperView needs a pickFile'
        : value.isNotEmpty
        ? value
        : node.string('placeholder') ?? 'Choose a file';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          enabled: pick != null && !node.isDisabled,
          onTap: pick == null ? null : () => unawaited(_choose(context, pick)),
          title: Text(node.string('label') ?? ''),
          subtitle: ErrorText.of(node),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(color: valueColor(context, node)),
                ),
              ),
              if (node.file != null && node.progress == null)
                IconButton(
                  onPressed: node.isDisabled ? null : () => node.pick(null),
                  tooltip: 'Remove file',
                  icon: Icon(node.iconNamed('close')),
                ),
            ],
          ),
        ),
        if (node.progress case final sent?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LinearProgressIndicator(value: sent, semanticsLabel: 'Sending'),
          ),
      ],
    );
  }
}
