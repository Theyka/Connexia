import 'package:flutter/material.dart';

import 'popover.dart';

Future<T?> showContextMenuAt<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<PopupMenuEntry<T>> items,
  Offset offset = const Offset(0, 16),
  T? initialValue,
  double? width,
}) {
  // On top of the whole window, so a click anywhere closes it.
  final overlay =
      Overlay.of(context, rootOverlay: true).context.findRenderObject()
          as RenderBox;
  final local = overlay.globalToLocal(globalPosition) - offset;
  return showMenu<T>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromLTRB(local.dx, local.dy, local.dx, local.dy),
    items: items,
    initialValue: initialValue,
    popUpAnimationStyle: menuAnimation,
    constraints: width == null ? null : BoxConstraints.tightFor(width: width),
  );
}
