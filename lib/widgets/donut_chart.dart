import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ring chart with a label in the middle.
class DonutChart extends StatelessWidget {
  final List<(double, Color)> segments;
  final String centerTitle;
  final String centerSub;
  final double size;
  const DonutChart({
    super.key,
    required this.segments,
    required this.centerTitle,
    this.centerSub = '',
    this.size = 170,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        CustomPaint(
          size: Size(size, size),
          painter: _DonutPainter(segments, t.colorScheme.surfaceContainerHighest),
        ),
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text(centerTitle,
              style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          if (centerSub.isNotEmpty)
            Text(centerSub,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ]),
      ]),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> segments;
  final Color track;
  _DonutPainter(this.segments, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 20.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke,
        size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);

    final total = segments.fold(0.0, (s, e) => s + e.$1);
    if (total <= 0) return;
    const gap = 0.035; // radians between segments
    double start = -math.pi / 2;
    for (final (value, color) in segments) {
      final sweep = value / total * math.pi * 2;
      final visible = segments.length > 1 ? math.max(0.0, sweep - gap) : sweep;
      if (visible > 0) {
        canvas.drawArc(
            rect,
            start + (segments.length > 1 ? gap / 2 : 0),
            visible,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke
              ..strokeCap = StrokeCap.butt
              ..color = color);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => true;
}
