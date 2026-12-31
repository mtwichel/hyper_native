import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/control.dart';
import '../core/element.dart';
import 'registry.dart';

/// The words of a `text`, with its `b`, `i`, `s`, `code` and `link`. Any other tag shows only its words.
class InlineText extends StatefulWidget {
  const InlineText(this.node, {super.key, this.align, this.style, this.maxLines});
  final Node node;
  final TextAlign? align;
  final TextStyle? style;
  final int? maxLines;

  @override
  State<InlineText> createState() => _InlineTextState();
}

class _InlineTextState extends State<InlineText> {
  final _recognizers = <TapGestureRecognizer>[];
  int? _focused;

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _forget() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    final InlineText(:node, :align, :style, :maxLines) = widget;
    _forget();
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    if (node.element.children.isEmpty) {
      return Text(node.text, textAlign: align, style: style, maxLines: maxLines, overflow: overflow);
    }

    final color = Theme.of(context).colorScheme.primary;
    final links = <VoidCallback>[];
    InlineSpan span(Element element, {GestureRecognizer? link, List<TextDecoration> lines = const []}) {
      TextStyle? style;
      // A line replaces the one around it, so each part gets all of its own.
      TextDecoration withLine(TextDecoration line) => TextDecoration.combine(lines = [...lines, line]);
      switch (element.tag) {
        case 'b':
          style = const TextStyle(fontWeight: FontWeight.bold);
        case 'i':
          style = const TextStyle(fontStyle: FontStyle.italic);
        case 's':
          style = TextStyle(decoration: withLine(TextDecoration.lineThrough));
        case 'code':
          // Apple's systems have no font of the first name.
          style = const TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Menlo', 'Consolas']);
        case 'link' when element.isDisabled:
          style = TextStyle(color: Theme.of(context).disabledColor);
        case 'link' when element.isTappable:
          final perform = node.at(element).perform;
          _recognizers.add(link = TapGestureRecognizer()..onTap = perform);
          style = TextStyle(
            color: color,
            decoration: withLine(TextDecoration.underline),
            decorationColor: color,
            backgroundColor: _focused == links.length ? color.withValues(alpha: 0.2) : null,
          );
          links.add(perform);
      }
      final isLeaf = element.children.isEmpty;
      return TextSpan(
        text: isLeaf ? element.text : null,
        // Flutter asks only the span that was hit, not the ones around it.
        recognizer: isLeaf ? link : null,
        mouseCursor: isLeaf && link != null ? SystemMouseCursors.click : null,
        style: style,
        children: isLeaf
            ? null
            : [for (final child in element.children) span(child, link: link, lines: lines)],
      );
    }

    Widget child = Text.rich(
      span(node.element),
      textAlign: align,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
    if (links.isEmpty) return child;
    // Words can't have the keyboard's focus in Flutter, so each link has something around the text that can.
    for (final (index, perform) in links.indexed) {
      child = FocusTraversalOrder(
        order: NumericFocusOrder(index.toDouble()),
        child: FocusableActionDetector(
          includeFocusSemantics: false,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => perform()),
            ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => perform()),
          },
          onShowFocusHighlight: (isFocused) => setState(() {
            if (isFocused) {
              _focused = index;
            } else if (_focused == index) {
              _focused = null;
            }
          }),
          child: child,
        ),
      );
    }
    return FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: child);
  }
}
