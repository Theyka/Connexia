import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// How menus and popovers appear: noticeable, but nobody waits for it.
const menuAnimation = AnimationStyle(
  duration: Duration(milliseconds: 130),
  reverseDuration: Duration(milliseconds: 80),
  curve: Curves.easeOutCubic,
);

/// Opens a small box right below what [anchor] draws, or above it when there
/// is no room. It is as wide as the anchor unless [width] is given.
Future<T?> showPopover<T>({
  required BuildContext context,
  required BuildContext anchor,
  required WidgetBuilder builder,
  double? width,
}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return Navigator.of(context).push(
    _PopoverRoute<T>(
      anchor: box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
      width: width,
      builder: builder,
    ),
  );
}

class _PopoverRoute<T> extends PopupRoute<T> {
  _PopoverRoute({
    required this.anchor,
    required this.width,
    required this.builder,
  });

  final Rect anchor;
  final double? width;
  final WidgetBuilder builder;

  @override
  Duration get transitionDuration => menuAnimation.duration!;

  @override
  Duration get reverseTransitionDuration => menuAnimation.reverseDuration!;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => 'Dismiss';

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final shown = CurvedAnimation(
      parent: animation,
      curve: menuAnimation.curve!,
    );
    return CustomSingleChildLayout(
      delegate: _PopoverLayout(anchor, width),
      child: FadeTransition(
        opacity: shown,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(shown),
          alignment: Alignment.topCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppColors.border),
                boxShadow: AppColors.popShadow,
              ),
              child: builder(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout(this.anchor, this.width);

  final Rect anchor;
  final double? width;

  static const double _gap = 4;
  static const double _margin = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxW = math.max(200.0, constraints.maxWidth - _margin * 2);
    final w = (width ?? anchor.width).clamp(200.0, maxW).toDouble();
    final maxH = math.max(160.0, constraints.maxHeight - _margin * 2);
    return BoxConstraints(minWidth: w, maxWidth: w, maxHeight: maxH);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var top = anchor.bottom + _gap;
    if (top + childSize.height > size.height - _margin) {
      final above = anchor.top - childSize.height - _gap;
      top = above >= _margin
          ? above
          : math.max(_margin, size.height - childSize.height - _margin);
    }
    final left = anchor.left
        .clamp(
          _margin,
          math.max(_margin, size.width - childSize.width - _margin),
        )
        .toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.width != width;
}
