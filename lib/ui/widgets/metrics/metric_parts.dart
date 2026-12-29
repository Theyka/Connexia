import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../utils/formats.dart';
import '../../utils/metrics_text.dart';
import '../kit.dart';

TextStyle get smallText =>
    TextStyle(fontSize: 12.5, color: AppColors.textSecondary);
TextStyle get cellText =>
    TextStyle(fontSize: 13.5, color: AppColors.textSecondary);
TextStyle get codeText => TextStyle(
  fontFamily: 'JetBrainsMono',
  fontSize: 12.5,
  height: 1.5,
  color: AppColors.textSecondary,
);

const _tabularFigures = [FontFeature.tabularFigures()];

PillKind levelPill(Level level) => switch (level) {
  Level.good => PillKind.ok,
  Level.warn => PillKind.warn,
  Level.bad => PillKind.bad,
};

Color levelText(Level level) => switch (level) {
  Level.good => AppColors.textSecondary,
  Level.warn => AppColors.warning,
  Level.bad => AppColors.danger,
};

class MetricBox extends StatelessWidget {
  const MetricBox({super.key, required this.child, this.padding = 16});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: OnCard(child: child),
    );
  }
}

/// A [MetricBox] with an icon and a title.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.help,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? help;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return MetricBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Icon(icon, size: 16, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.14,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (help != null) ...[
                        const SizedBox(width: 6),
                        HelpMark(help!),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class HelpMark extends StatelessWidget {
  const HelpMark(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: text,
      constraints: const BoxConstraints(maxWidth: 280),
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 8),
      child: Icon(Icons.help_outline, size: 13, color: AppColors.textFaint),
    );
  }
}

class MetricSectionTitle extends StatelessWidget {
  const MetricSectionTitle(this.title, this.sub, {super.key});

  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(sub, style: smallText),
        ],
      ),
    );
  }
}

class BigValue extends StatelessWidget {
  const BigValue(this.value, [this.unit = '', Key? key]) : super(key: key);

  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: value,
        style: TextStyle(
          fontSize: 29,
          height: 1.1,
          fontWeight: FontWeight.w600,
          letterSpacing: -1.1,
          color: AppColors.textPrimary,
          fontFeatures: _tabularFigures,
        ),
        children: [
          if (unit.isNotEmpty)
            TextSpan(
              text: ' $unit',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                letterSpacing: 0,
                color: AppColors.textSecondary,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class LevelBar extends StatelessWidget {
  const LevelBar(this.pct, {super.key, this.level});

  final double pct;
  final Level? level;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        value: (pct / 100).clamp(0, 1).toDouble(),
        minHeight: 7,
        backgroundColor: AppColors.track,
        color: switch (level ?? pctLevel(pct)) {
          Level.good => AppColors.chart,
          Level.warn => AppColors.warningDot,
          Level.bad => AppColors.dangerDot,
        },
      ),
    );
  }
}

/// Cards of the same height next to each other, as many as fit without
/// leaving a gap in the last row.
class CardRows extends StatelessWidget {
  const CardRows({super.key, required this.minWidth, required this.children});

  final double minWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const gap = 12.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Two small cards still fit next to each other on a phone.
        final min = width < 480 ? minWidth * 0.7 : minWidth;
        var columns = ((width + gap) ~/ (min + gap)).clamp(1, children.length);
        while (columns > 1 && children.length % columns != 0) {
          columns--;
        }
        return Column(
          children: [
            for (var start = 0; start < children.length; start += columns) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + columns; i++) ...[
                      if (i > start) const SizedBox(width: gap),
                      Expanded(child: children[i]),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A refresh button that turns into a spinner while it works.
class RefreshButton extends StatefulWidget {
  const RefreshButton({
    super.key,
    required this.tooltip,
    required this.onRefresh,
    this.busy = false,
  });

  final String tooltip;
  final Future<void> Function() onRefresh;
  final bool busy;

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton> {
  bool _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      await Future.wait([
        widget.onRefresh(),
        // Long enough to see that something happened.
        Future<void>.delayed(const Duration(milliseconds: 400)),
      ]);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.busy || _running) {
      return const SizedBox.square(
        dimension: 32,
        child: Center(
          child: SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return ToolButton(
      icon: Icons.refresh,
      iconSize: 18,
      tooltip: widget.tooltip,
      onTap: _run,
    );
  }
}

class BusyBlock extends StatelessWidget {
  const BusyBlock({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

typedef Reading = (DateTime, double);

/// The time, with the day when it was not today.
String readingTime(DateTime at) {
  final text = formatMinute(at);
  return formatDay(at) == formatDay(DateTime.now())
      ? text.split(' ').last
      : text;
}

/// One value over time. Pointing at the line shows the reading there.
class HistoryChart extends StatefulWidget {
  const HistoryChart({
    super.key,
    required this.title,
    required this.readings,
    required this.format,
  });

  final String title;
  final List<Reading> readings;
  final String Function(double) format;

  @override
  State<HistoryChart> createState() => _HistoryChartState();
}

class _HistoryChartState extends State<HistoryChart> {
  Reading? _pointed;

  /// At most [target] points; each is the average of the readings it stands
  /// for.
  static List<Reading> _thin(List<Reading> readings, [int target = 240]) {
    if (readings.length <= target) return readings;
    final step = readings.length / target;
    return [
      for (var i = 0; i < target; i++)
        () {
          final part = readings.sublist(
            (i * step).floor(),
            math.min(((i + 1) * step).ceil(), readings.length),
          );
          final sum = part.fold(0.0, (sum, reading) => sum + reading.$2);
          return (part.first.$1, sum / part.length);
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.readings;
    final points = _thin(all);
    final pointed = _pointed;
    final String summary;
    if (all.isEmpty) {
      summary = '';
    } else if (pointed != null) {
      summary = '${widget.format(pointed.$2)} at ${readingTime(pointed.$1)}';
    } else {
      final sum = all.fold(0.0, (sum, reading) => sum + reading.$2);
      final peak = all.map((reading) => reading.$2).reduce(math.max);
      summary =
          '${widget.format(sum / all.length)} on average, '
          '${widget.format(peak)} at most';
    }
    return MetricBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(summary, style: smallText),
            ],
          ),
          const SizedBox(height: 6),
          if (points.length < 2)
            SizedBox(
              height: 126,
              child: Center(
                child: Text('Not enough readings yet', style: smallText),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                void point(Offset at) {
                  final first = points.first.$1;
                  final span = points.last.$1.difference(first);
                  final share = (at.dx / constraints.maxWidth).clamp(0.0, 1.0);
                  final time = first.add(span * share);
                  final nearest = points.reduce(
                    (a, b) =>
                        a.$1.difference(time).abs() <=
                            b.$1.difference(time).abs()
                        ? a
                        : b,
                  );
                  if (nearest != _pointed) setState(() => _pointed = nearest);
                }

                return MouseRegion(
                  onHover: (event) => point(event.localPosition),
                  onExit: (_) => setState(() => _pointed = null),
                  child: GestureDetector(
                    onTapDown: (details) => point(details.localPosition),
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, 110),
                      painter: _LinePainter(
                        points: points,
                        pointed: pointed,
                        line: AppColors.chart,
                        guide: AppColors.border,
                        cursor: AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  readingTime(points.first.$1),
                  style: smallText.copyWith(fontSize: 12),
                ),
                Text(
                  readingTime(points.last.$1),
                  style: smallText.copyWith(fontSize: 12),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.points,
    required this.pointed,
    required this.line,
    required this.guide,
    required this.cursor,
  });

  final List<Reading> points;
  final Reading? pointed;
  final Color line;
  final Color guide;
  final Color cursor;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 6.0;
    final height = size.height - top * 2;
    final start = points.first.$1.millisecondsSinceEpoch;
    final span = math.max(1, points.last.$1.millisecondsSinceEpoch - start);
    final most =
        points.fold(1.0, (most, point) => math.max(most, point.$2)) * 1.15;
    Offset place(Reading reading) => Offset(
      size.width * (reading.$1.millisecondsSinceEpoch - start) / span,
      top + height * (1 - reading.$2.clamp(0, most) / most),
    );

    final guides = Paint()..color = guide;
    for (final share in [0.25, 0.5, 0.75, 1.0]) {
      final y = top + height * share;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guides);
    }

    final offsets = points.map(place).toList();
    final path = Path()..addPolygon(offsets, false);
    final below = Path.from(path)
      ..lineTo(size.width, top + height)
      ..lineTo(0, top + height)
      ..close();
    canvas
      ..drawPath(below, Paint()..color = line.withValues(alpha: 0.14))
      ..drawPath(
        path,
        Paint()
          ..color = line
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );

    if (pointed case final reading?) {
      final at = place(reading);
      canvas
        ..drawLine(
          Offset(at.dx, top),
          Offset(at.dx, top + height),
          Paint()..color = cursor,
        )
        ..drawCircle(at, 4, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points != points ||
      old.pointed != pointed ||
      old.line != line ||
      old.guide != guide;
}
