import 'package:flutter/material.dart';

import '../data/models.dart';
import '../util/jalali.dart';

/// Minimal line chart of weight over time (no external package).
class WeightChart extends StatelessWidget {
  const WeightChart({super.key, required this.measurements});

  /// Newest first (as returned by Store).
  final List<Measurement> measurements;

  @override
  Widget build(BuildContext context) {
    final pts = measurements.where((m) => m.weight != null).take(60).toList().reversed.toList();
    if (pts.length < 2) {
      return const SizedBox(
        height: 80,
        child: Center(child: Text('برای نمودار حداقل دو اندازه‌گیری لازم است.')),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 200,
      child: Directionality(
        // time axis always runs left -> right
        textDirection: TextDirection.ltr,
        child: CustomPaint(
          painter: _ChartPainter(
            pts,
            line: scheme.primary,
            grid: scheme.outlineVariant,
            text: scheme.onSurfaceVariant,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.pts, {required this.line, required this.grid, required this.text});

  final List<Measurement> pts;
  final Color line;
  final Color grid;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0;
    const bottom = 22.0;
    const top = 8.0;
    final w = size.width - left - 8;
    final h = size.height - bottom - top;

    final weights = pts.map((m) => m.weight!).toList();
    var minW = weights.reduce((a, b) => a < b ? a : b);
    var maxW = weights.reduce((a, b) => a > b ? a : b);
    if (maxW - minW < 1) {
      minW -= 0.5;
      maxW += 0.5;
    }
    final t0 = pts.first.time.millisecondsSinceEpoch.toDouble();
    final t1 = pts.last.time.millisecondsSinceEpoch.toDouble();
    final span = (t1 - t0) <= 0 ? 1.0 : (t1 - t0);

    Offset pos(Measurement m) => Offset(
          left + (m.time.millisecondsSinceEpoch - t0) / span * w,
          top + (1 - (m.weight! - minW) / (maxW - minW)) * h,
        );

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = top + h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      final v = maxW - (maxW - minW) * i / 4;
      _label(canvas, fmtNum(v), Offset(2, y - 7));
    }

    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final p = pos(pts[i]);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    final dot = Paint()..color = line;
    for (final m in pts) {
      canvas.drawCircle(pos(m), 3, dot);
    }

    _label(canvas, jalaliDate(pts.first.time), Offset(left, size.height - 16));
    final last = jalaliDate(pts.last.time);
    _label(canvas, last, Offset(left + w - last.length * 6.5, size.height - 16));
  }

  void _label(Canvas canvas, String s, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: text, fontSize: 11)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.pts != pts;
}
