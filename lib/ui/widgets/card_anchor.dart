import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps one card at its height on the screen while a side panel opens or
/// closes. The page gets another width then, and with it other columns, so
/// without this the card would end up somewhere else.
///
/// Every list of cards is an [AnchoredCards]. They say where the card is in the
/// new layout, and the [AnchoredScrollView] scrolls there, all before
/// anything is painted.
class CardAnchor {
  String? _card;

  /// Where the top of the card belongs, from the top of the page.
  double _at = 0;

  /// Where the card was in the old layout, from the start of the content. Null
  /// when it was not on the screen.
  double? _before;

  /// Where the card is in the new layout, from the start of the content.
  double? _top;

  void hold(String card, double at, {double? before}) {
    _card = card;
    _at = at;
    _before = before;
    _top = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _release());
  }

  void _release() {
    _card = null;
    _top = null;
  }
}

/// Cards of a page with a [CardAnchor]. Without a [grid] they are rows whose
/// height does not depend on the width.
class AnchoredCards extends SingleChildRenderObjectWidget {
  const AnchoredCards({
    super.key,
    required this.anchor,
    required this.indexOf,
    this.grid,
    required Widget sliver,
  }) : super(child: sliver);

  final CardAnchor anchor;
  final int Function(String card) indexOf;
  final SliverGridDelegate? grid;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnchoredCards(anchor, indexOf, grid);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderAnchoredCards renderObject,
  ) {
    renderObject
      ..anchor = anchor
      ..indexOf = indexOf
      ..grid = grid;
  }
}

class _RenderAnchoredCards extends RenderProxySliver {
  _RenderAnchoredCards(this.anchor, this.indexOf, this.grid);

  CardAnchor anchor;
  int Function(String card) indexOf;
  SliverGridDelegate? grid;

  /// Where these cards started in the last layout.
  double? _start;

  @override
  void performLayout() {
    super.performLayout();
    final start = constraints.precedingScrollExtent;
    final oldStart = _start;
    _start = start;
    final card = anchor._card;
    if (card == null) return;
    final index = indexOf(card);
    if (index < 0) return;
    final grid = this.grid;
    if (grid != null) {
      final place = grid.getLayout(constraints).getGeometryForChildIndex(index);
      anchor._top = start + place.scrollOffset;
    } else if ((oldStart, anchor._before) case (final from?, final top?)) {
      anchor._top = top + start - from;
    }
  }
}

/// The scrolling area of a page with a [CardAnchor].
class AnchoredScrollView extends CustomScrollView {
  const AnchoredScrollView({
    super.key,
    required this.cardAnchor,
    super.controller,
    super.physics,
    super.slivers,
  });

  final CardAnchor cardAnchor;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => _AnchoredViewport(
    cardAnchor: cardAnchor,
    axisDirection: axisDirection,
    offset: offset,
    slivers: slivers,
  );
}

class _AnchoredViewport extends Viewport {
  _AnchoredViewport({
    required this.cardAnchor,
    required super.axisDirection,
    required super.offset,
    super.slivers,
  });

  final CardAnchor cardAnchor;

  @override
  RenderViewport createRenderObject(BuildContext context) =>
      _RenderAnchoredViewport(
        cardAnchor,
        axisDirection: axisDirection,
        crossAxisDirection: Viewport.getDefaultCrossAxisDirection(
          context,
          axisDirection,
        ),
        offset: offset,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnchoredViewport renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.cardAnchor = cardAnchor;
  }
}

class _RenderAnchoredViewport extends RenderViewport {
  _RenderAnchoredViewport(
    this.cardAnchor, {
    required super.axisDirection,
    required super.crossAxisDirection,
    required super.offset,
  });

  CardAnchor cardAnchor;

  @override
  void performLayout() {
    super.performLayout();
    final top = cardAnchor._top;
    final offset = this.offset;
    if (top == null || offset is! ScrollPosition) return;
    final wanted = (top - cardAnchor._at).clamp(
      offset.minScrollExtent,
      offset.maxScrollExtent,
    );
    cardAnchor._release();
    final correction = wanted - offset.pixels;
    if (correction.abs() < 0.01) return;
    offset.correctBy(correction);
    super.performLayout();
  }
}
