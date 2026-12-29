import 'dart:math' as math;

import 'package:flutter/material.dart';

enum WindowShape { minimize, maximize, restore, close }

/// The icon of a window button. It is so small that a line between two pixels
/// turns into a gray smear, so every line is placed on whole pixels.
class WindowIcon extends StatelessWidget {
  const WindowIcon(this.shape, {super.key, required this.color});

  final WindowShape shape;
  final Color color;

  static const double _size = 11;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.devicePixelRatioOf(context);
    return ExcludeSemantics(
      child: Builder(
        builder: (context) => CustomPaint(
          size: const Size.square(_size),
          painter: _WindowIconPainter(
            shape,
            color,
            scale,
            () => (context.findRenderObject()! as RenderBox).localToGlobal(
              Offset.zero,
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowIconPainter extends CustomPainter {
  const _WindowIconPainter(this.shape, this.color, this.scale, this.position);

  final WindowShape shape;
  final Color color;
  final double scale;
  final Offset Function() position;

  @override
  void paint(Canvas canvas, Size size) {
    // From here on, one unit is one pixel of the screen.
    final at = position() * scale;
    canvas
      ..scale(1 / scale)
      ..translate(at.dx.roundToDouble() - at.dx, at.dy.roundToDouble() - at.dy);

    final line = math.max(1.0, (scale * 0.9).roundToDouble());
    final side = (size.width * scale).roundToDouble();
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = line;

    // The middle of the first and of the last line.
    final a = line / 2;
    final b = side - line / 2;
    final radius = Radius.circular((2 * scale).roundToDouble());

    switch (shape) {
      case WindowShape.minimize:
        final y = ((side - line) / 2).floorToDouble() + a;
        canvas.drawLine(Offset(0, y), Offset(side, y), paint);
      case WindowShape.maximize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(a, a, b, b), radius),
          paint,
        );
      case WindowShape.restore:
        // The window behind only shows its top right corner.
        final step = (2 * scale).roundToDouble();
        final corner = Radius.circular(radius.x + line);
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(a, a + step, b - step, b),
              radius,
            ),
            paint,
          )
          ..drawPath(
            Path()
              ..moveTo(step + line, a)
              ..lineTo(b - corner.x, a)
              ..arcToPoint(Offset(b, a + corner.y), radius: corner)
              ..lineTo(b, side - step - line),
            paint,
          );
      case WindowShape.close:
        paint
          ..strokeWidth = line * 1.2
          ..strokeCap = StrokeCap.square;
        canvas
          ..drawLine(Offset(a, a), Offset(b, b), paint)
          ..drawLine(Offset(b, a), Offset(a, b), paint);
    }
  }

  @override
  bool shouldRepaint(_WindowIconPainter old) =>
      old.shape != shape || old.color != color || old.scale != scale;
}
