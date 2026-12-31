import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import '../core/slot.dart';
import 'core_components.dart';
import 'element_view.dart';
import 'registry.dart';

/// Cards in a row that scrolls sideways, of which only those in view are built.
class CarouselRow extends StatefulWidget {
  const CarouselRow(this.node, {super.key});
  final Node node;

  @override
  State<CarouselRow> createState() => _CarouselRowState();
}

class _CarouselRowState extends State<CarouselRow> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode focus, KeyEvent event) {
    // The focus on a card moves by itself.
    if (!focus.hasPrimaryFocus || event is KeyUpEvent) return KeyEventResult.ignored;
    final isLeft = event.logicalKey == LogicalKeyboardKey.arrowLeft;
    if (!isLeft && event.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    final isForward = isLeft == (Directionality.of(context) == TextDirection.rtl);
    final position = _controller.position;
    final offset = (position.pixels + position.viewportDimension * (isForward ? 0.8 : -0.8)).clamp(
      0.0,
      position.maxScrollExtent,
    );
    // At either end the focus may leave.
    if (offset == position.pixels) return KeyEventResult.ignored;
    _controller.animateTo(offset, duration: Durations.short4, curve: Curves.easeOut);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final cards = keyed(node.element.children);
    final indexes = {for (final (index, (key, _)) in cards.indexed) key: index};
    final spacing = node.number('spacing') ?? 12;
    final isRow = RowScope.isRow(context);
    final scrolling = ScrollConfiguration.of(context);
    final list = ScrollConfiguration(
      // By default a mouse can't drag.
      behavior: scrolling.copyWith(dragDevices: {...scrolling.dragDevices, PointerDeviceKind.mouse}),
      child: ListView.builder(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: isRow ? rowPadding.left : node.number('padding') ?? 0),
        itemCount: cards.length,
        findChildIndexCallback: (key) => indexes[(key as ValueKey<String>).value],
        itemBuilder: (context, index) => Padding(
          key: ValueKey(cards[index].$1),
          padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : spacing),
          child: _Card(
            width: node.number('item-width'),
            child: RowScope(isRow: false, child: ElementView(cards[index].$2, node.screen)),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: node.string('label'),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: isRow ? rowPadding.top : 0),
        // It can have the focus itself, so that the arrow keys reach cards without a control.
        child: Focus(
          onKeyEvent: _onKey,
          child: Builder(
            builder: (context) => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: Focus.of(context).hasPrimaryFocus ? Theme.of(context).focusColor : null,
              ),
              child: TextAlignScope(TextAlign.start, child: _HighestCard(child: list)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes a horizontal list as high as its highest card so far. The list itself needs to be told a height.
class _HighestCard extends SingleChildRenderObjectWidget {
  const _HighestCard({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHighestCard();

  // Anything in the cards may have changed.
  @override
  void updateRenderObject(BuildContext context, _RenderHighestCard renderObject) =>
      renderObject.markNeedsLayout();
}

class _RenderHighestCard extends RenderProxyBox {
  final cards = <_RenderCard>{};
  double height = 0;

  @override
  void performLayout() {
    void layOut() => child!.layout(
      BoxConstraints.tightFor(width: constraints.maxWidth, height: height),
      parentUsesSize: true,
    );
    layOut();
    final highest = cards.fold(0.0, (highest, card) => max(highest, card.naturalHeight));
    if (highest != height) {
      height = highest;
      layOut();
    }
    size = constraints.constrain(child!.size);
  }

  /// While scrolling, the list is laid out without this.
  void grow() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (attached) markNeedsLayout();
  });

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, height));
  @override
  double computeMinIntrinsicHeight(double width) => height;
  @override
  double computeMaxIntrinsicHeight(double width) => height;
}

/// A card with a height of its own, and as wide as it should be, or else as it needs to be, up to 280.
class _Card extends SingleChildRenderObjectWidget {
  const _Card({this.width, super.child});
  final double? width;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCard(width);
  @override
  void updateRenderObject(BuildContext context, _RenderCard renderObject) => renderObject.width = width;
}

class _RenderCard extends RenderProxyBox {
  _RenderCard(this._width);
  double? _width;
  set width(double? width) {
    if (width == _width) return;
    _width = width;
    markNeedsLayout();
  }

  double naturalHeight = 0;
  _RenderHighestCard? _row;

  @override
  void performLayout() {
    child!.layout(BoxConstraints(minWidth: _width ?? 0, maxWidth: _width ?? 280), parentUsesSize: true);
    naturalHeight = child!.size.height;
    size = constraints.constrain(child!.size);
    RenderObject? above = parent;
    while (above != null && above is! _RenderHighestCard) {
      above = above.parent;
    }
    _row = above as _RenderHighestCard?;
    _row?.cards.add(this);
    if (naturalHeight > constraints.maxHeight) _row?.grow();
  }

  @override
  void detach() {
    _row?.cards.remove(this);
    super.detach();
  }
}
