import 'dart:math' as math;
import 'package:flutter/material.dart';

class ChartSeries {
  final String name;
  final List<double> values; // one value per x step
  final Color color;
  const ChartSeries(this.name, this.values, this.color);
}

/// Lightweight multi-series line chart (no external chart package).
class SimpleLineChart extends StatelessWidget {
  final List<ChartSeries> series;
  final String Function(double) yLabel;
  final String Function(int) xLabel;
  final double height;
  const SimpleLineChart({
    super.key,
    required this.series,
    required this.yLabel,
    required this.xLabel,
    this.height = 180,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _Painter(series, yLabel, xLabel,
                t.colorScheme.outlineVariant, t.colorScheme.onSurfaceVariant),
          ),
        ),
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 16, children: [
              for (final s in series)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 12, height: 3, color: s.color),
                  const SizedBox(width: 6),
                  Text(s.name, style: t.textTheme.bodySmall),
                ]),
            ]),
          ),
      ],
    );
  }
}

class _Painter extends CustomPainter {
  final List<ChartSeries> series;
  final String Function(double) yLabel;
  final String Function(int) xLabel;
  final Color grid;
  final Color text;
  _Painter(this.series, this.yLabel, this.xLabel, this.grid, this.text);

  @override
  void paint(Canvas canvas, Size size) {
    final all = series.expand((s) => s.values).toList();
    if (all.isEmpty) return;
    final maxLen = series.map((s) => s.values.length).reduce(math.max);
    if (maxLen < 2) return;
    double maxY = all.reduce(math.max);
    double minY = math.min(0.0, all.reduce(math.min));
    if (maxY == minY) maxY = minY + 1;

    const left = 56.0, bottom = 20.0, top = 6.0, right = 8.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);

    for (int i = 0; i <= 4; i++) {
      final v = minY + (maxY - minY) * i / 4;
      final y = top + h - h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      tp.text = TextSpan(
          text: yLabel(v), style: TextStyle(fontSize: 10, color: text));
      tp.layout(maxWidth: left - 4);
      tp.paint(canvas, Offset(left - 4 - tp.width, y - tp.height / 2));
    }
    const ticks = 4;
    for (int i = 0; i <= ticks; i++) {
      final idx = ((maxLen - 1) * i / ticks).round();
      final x = left + w * idx / (maxLen - 1);
      tp.text = TextSpan(
          text: xLabel(idx), style: TextStyle(fontSize: 10, color: text));
      tp.layout();
      final double dx = (x - tp.width / 2).clamp(0.0, math.max(0.0, size.width - tp.width)).toDouble();
      tp.paint(canvas, Offset(dx, top + h + 4));
    }

    for (final s in series) {
      if (s.values.length < 2) continue;
      final path = Path();
      for (int i = 0; i < s.values.length; i++) {
        final x = left + w * i / (maxLen - 1);
        final y = top + h - h * (s.values[i] - minY) / (maxY - minY);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}

/// Horizontal bar list (category spend vs budget).
class BarList extends StatelessWidget {
  final List<(String, double, double?)> items; // label, value, budget
  final String Function(double) fmt;
  const BarList({super.key, required this.items, required this.fmt});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (items.isEmpty) return const Text('No spending recorded this month yet.');
    final maxV = items
        .map((e) => math.max(e.$2, e.$3 ?? 0.0))
        .reduce(math.max)
        .clamp(1.0, double.infinity);
    return Column(children: [
      for (final (label, v, budget) in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(label)),
              Text(budget != null ? '${fmt(v)} / ${fmt(budget)}' : fmt(v),
                  style: TextStyle(
                      color: budget != null && v > budget ? cs.error : null,
                      fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (v / maxV).clamp(0.0, 1.0),
                minHeight: 8,
                color: budget != null && v > budget ? cs.error : cs.primary,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
          ]),
        ),
    ]);
  }
}
