import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// The thin icons of the Connexia design, drawn on a square of 24.
///
/// They are written like the path of an SVG, with two additions: `R` is a
/// rectangle (left, top, width, height, corner radius) and `O` a circle
/// (center, radius).
enum LineShape {
  server('R3 4 18 7 2R3 13 18 7 2M7 7.5h.01M7 16.5h.01'),
  folder(
    'M3 7.5A2.5 2.5 0 0 1 5.5 5H9l2 2h7.5A2.5 2.5 0 0 1 21 9.5v7a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 16.5z',
  ),
  chart('M4 4v16h16M7.5 14.5l3.5-4 3 2.5 5-6'),
  tunnel('R9 3 6 5 1.2R3 16 6 5 1.2R15 16 6 5 1.2M12 8v4M6 16v-2h12v2'),
  code('M9 7l-5 5 5 5M15 7l5 5-5 5'),
  key('O8 15.5 4M10.9 12.6l8.6-8.6M16.5 7l3 3M14 9.5l2 2'),
  shield(
    'M12 3 5 6v5.5c0 4.4 3 8.2 7 9.5 4-1.3 7-5.1 7-9.5V6zM9 12l2.2 2.2L15.5 10',
  ),
  list('M9 6h12M9 12h12M9 18h12M4 6h.01M4 12h.01M4 18h.01'),
  users(
    'O9 8 3.5M2.5 20c.8-3.4 3.4-5.5 6.5-5.5s5.7 2.1 6.5 5.5M16 4.6a3.5 3.5 0 0 1 0 6.8M18.5 14.9c1.6.8 2.7 2.6 3 5.1',
  ),
  settings(
    'O12 12 3M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z',
  ),
  sidebar('R3 4.5 18 15 3M9 4.5v15'),
  cloud('M7 18.5a4.5 4.5 0 0 1-.6-8.96A6 6 0 0 1 18 9a4.75 4.75 0 0 1-.5 9.5z'),
  cloudOff(
    'M7 18.5a4.5 4.5 0 0 1-.6-8.96A6 6 0 0 1 18 9a4.75 4.75 0 0 1-.5 9.5zM4 4l16 16',
  ),
  cloudUp(
    'M7 18.5a4.5 4.5 0 0 1-.6-8.96A6 6 0 0 1 18 9a4.75 4.75 0 0 1-.5 9.5zM12 15.5v-4.5M10 12.7l2-2 2 2',
  ),
  search('O11 11 6.5M20 20l-4.2-4.2'),
  monitor('R2.5 4 19 13 2.5M8.5 20.5h7M12 17v3.5'),
  keyboard(
    'R2.5 6 19 12 2.5M6.5 10h.01M10 10h.01M14 10h.01M17.5 10h.01M8 14h8',
  ),
  power('M12 3v8M6.5 6.5a8 8 0 1 0 11 0'),
  lock('R4.5 10.5 15 10 2M8 10.5v-3a4 4 0 0 1 8 0v3'),
  close('M6.5 6.5l11 11M17.5 6.5l-11 11'),
  chevronDown('M6 9l6 6 6-6');

  const LineShape(this.data);

  final String data;

  static final _paths = <LineShape, Path>{};

  Path get path => _paths[this] ??= _parse(data);
}

final _token = RegExp(r'[a-zA-Z]|-?\d*\.?\d+');

Path _parse(String data) {
  final tokens = _token.allMatches(data).map((match) => match[0]!).toList();
  final path = Path();
  var at = 0;
  var pen = Offset.zero;
  var start = Offset.zero;
  // The second control point of the last curve, which `s` mirrors.
  Offset? control;
  var command = '';

  double number() => double.parse(tokens[at++]);
  Offset point(Offset from) => from + Offset(number(), number());

  while (at < tokens.length) {
    if (double.tryParse(tokens[at]) == null) {
      command = tokens[at++];
    } else if (command == 'm') {
      // More points after a move are lines.
      command = 'l';
    } else if (command == 'M') {
      command = 'L';
    }
    final relative = command == command.toLowerCase();
    final from = relative ? pen : Offset.zero;
    Offset? nextControl;
    switch (command.toUpperCase()) {
      case 'M':
        start = pen = point(from);
        path.moveTo(pen.dx, pen.dy);
      case 'L':
        pen = point(from);
        path.lineTo(pen.dx, pen.dy);
      case 'H':
        pen = Offset(from.dx + number(), pen.dy);
        path.lineTo(pen.dx, pen.dy);
      case 'V':
        pen = Offset(pen.dx, from.dy + number());
        path.lineTo(pen.dx, pen.dy);
      case 'C' || 'S':
        final a = command.toUpperCase() == 'C'
            ? point(from)
            : pen * 2 - (control ?? pen);
        final b = point(from);
        pen = point(from);
        nextControl = b;
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, pen.dx, pen.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final rotation = number();
        final large = number() == 1;
        final clockwise = number() == 1;
        pen = point(from);
        path.arcToPoint(
          pen,
          radius: radius,
          rotation: rotation,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
        pen = start;
      case 'R':
        final rect = Rect.fromLTWH(number(), number(), number(), number());
        path.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(number())));
      case 'O':
        final center = point(Offset.zero);
        path.addOval(Rect.fromCircle(center: center, radius: number()));
      default:
        throw FormatException('Unknown path command "$command"', data);
    }
    control = nextControl;
  }
  return path;
}

class LineIcon extends StatelessWidget {
  const LineIcon(this.shape, {super.key, this.size = 17, this.color});

  final LineShape shape;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _LinePainter(
          shape,
          color ?? IconTheme.of(context).color ?? AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.shape, this.color);

  final LineShape shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 24)
      ..drawPath(
        shape.path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.shape != shape || old.color != color;
}

/// A button that is only a [LineIcon].
class LineButton extends StatelessWidget {
  const LineButton({
    super.key,
    required this.shape,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final LineShape shape;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => HoverButton(
    icon: (color) => LineIcon(shape, color: color),
    tooltip: tooltip,
    onTap: onTap,
    selected: selected,
  );
}

/// A button that is only an icon.
class HoverButton extends StatefulWidget {
  const HoverButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.width = 32,
    this.selected = false,
  });

  final Widget Function(Color color) icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double width;
  final bool selected;

  @override
  State<HoverButton> createState() => _HoverButtonState();
}

class _HoverButtonState extends State<HoverButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: widget.width,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppColors.tint
                  : _hovered
                  ? AppColors.cardHover
                  : null,
              borderRadius: BorderRadius.circular(10),
            ),
            child: widget.icon(
              widget.selected
                  ? AppColors.accent
                  : _hovered
                  ? AppColors.textPrimary
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
