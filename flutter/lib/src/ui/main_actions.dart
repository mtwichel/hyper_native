import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'registry.dart';

/// What is below the content: the pinned buttons, and then [bar]. It moves up with the keyboard.
class PinnedActions extends StatelessWidget {
  const PinnedActions(this.pinned, {super.key, this.bar});
  final List<Node> pinned;
  final Widget? bar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        SafeArea(
          top: false,
          bottom: bar == null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(spacing: 8, children: [for (final node in pinned) _PinnedButton(node)]),
          ),
        ),
        ?bar,
      ],
    ),
  );
}

class FloatingActions extends StatelessWidget {
  const FloatingActions(this.floating, {super.key});
  final List<Node> floating;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: 12,
    children: [for (final node in floating) _FloatingButton(node)],
  );
}

class _PinnedButton extends StatelessWidget {
  const _PinnedButton(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onPressed = node.isEnabled ? node.perform : null;
    const size = Size.fromHeight(48);
    if (const {'secondary', 'outlined'}.contains(node.string('style'))) {
      return FilledButton.tonal(
        onPressed: onPressed,
        style: FilledButton.styleFrom(minimumSize: size),
        child: _Label(node),
      );
    }
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: size,
        backgroundColor: node.isDestructive ? scheme.error : null,
        foregroundColor: node.isDestructive ? scheme.onError : null,
      ),
      child: _Label(node),
    );
  }
}

class _FloatingButton extends StatelessWidget {
  const _FloatingButton(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (container, content) = switch (node) {
      // Material has no disabled one.
      _ when !node.isEnabled => (scheme.surfaceContainerHighest, scheme.onSurface.withValues(alpha: 0.38)),
      _ when node.isDestructive => (scheme.errorContainer, scheme.onErrorContainer),
      _ when const {'secondary', 'outlined'}.contains(node.string('style')) => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      _ => (scheme.primaryContainer, scheme.onPrimaryContainer),
    };
    return FloatingActionButton.extended(
      // Screens move on their own. The button would otherwise fly between them.
      heroTag: null,
      onPressed: node.isEnabled ? node.perform : null,
      backgroundColor: container,
      foregroundColor: content,
      label: _Label(node),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.node);
  final Node node;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      if (node.icon('icon') case final icon?) Icon(icon, size: 20),
      Flexible(child: Text(node.label)),
      if (node.string('badge') case final badge?) Badge(label: Text(badge)),
    ],
  );
}
