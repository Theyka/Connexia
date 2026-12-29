import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// The Connexia logo: two arrows that meet.
class ConnexiaMark extends StatelessWidget {
  const ConnexiaMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _MarkPainter(dark: AppColors.isDark),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, 64, 64, const Radius.circular(18)),
      Paint()..color = dark ? const Color(0xFF0B0C10) : Colors.white,
    );
    Paint stroke(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(14, 17)
        ..lineTo(27.5, 32)
        ..lineTo(14, 47),
      stroke(dark ? Colors.white : const Color(0xFF12141A)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(50, 17)
        ..lineTo(36.5, 32)
        ..lineTo(50, 47),
      stroke(dark ? AppColors.brand : const Color(0xFF0FAE6E)),
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.dark != dark;
}
