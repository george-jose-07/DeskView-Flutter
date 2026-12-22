import 'dart:math';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import 'common.dart';

// ---------- line chart ----------

const int historyLength = 60;

class Series {
  final String label;
  final List<double> values;
  final Color color;
  const Series(this.label, this.values, this.color);
}

class ChartPanel extends StatelessWidget {
  final String title;
  final List<Series> series;
  final double? fixedMax; // 100 for percentages; null = fit the data
  final String Function(double) format;

  const ChartPanel({
    super.key,
    required this.title,
    required this.series,
    required this.format,
    this.fixedMax,
  });

  @override
  Widget build(BuildContext context) {
    var top = fixedMax ?? 1.0;
    if (fixedMax == null) {
      for (final s in series) {
        for (final v in s.values) {
          top = max(top, v);
        }
      }
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final s in series)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: s.color),
                    const SizedBox(width: 5),
                    Text(
                      "${s.label} ${s.values.isEmpty ? '-' : format(s.values.last)}",
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              Muted("max ${format(top)}", size: 11),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 80,
            width: double.infinity,
            child: CustomPaint(painter: _LinePainter(series, top, context.palette.line)),
          ),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<Series> series;
  final double top;
  final Color base;
  _LinePainter(this.series, this.top, this.base);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()..color = base,
    );
    for (final s in series) {
      final data = s.values;
      if (data.length < 2) continue;

      // right-aligned: the newest reading sits at the right edge
      double x(int i) => size.width * (historyLength - data.length + i) / (historyLength - 1);
      double y(int i) => size.height * (1 - (data[i] / top).clamp(0.0, 1.0).toDouble());

      final line = Path()..moveTo(x(0), y(0));
      for (var i = 1; i < data.length; i++) {
        line.lineTo(x(i), y(i));
      }
      final area = Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(x(0), size.height)
        ..close();
      canvas.drawPath(area, Paint()..color = s.color.withValues(alpha: 0.12));
      canvas.drawPath(
        line,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  // The lists are updated in place, so always repaint
  @override
  bool shouldRepaint(_LinePainter old) => true;
}
