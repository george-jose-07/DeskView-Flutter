import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'motion.dart';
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
                    s.values.isEmpty
                        ? Text("${s.label} -", style: const TextStyle(fontSize: 11))
                        : CountUp(s.values.last, (v) => "${s.label} ${format(v)}",
                            style: const TextStyle(fontSize: 11)),
                  ],
                ),
              Muted("max ${format(top)}", size: 11),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 80,
            width: double.infinity,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: historyLength - 1.0,
                minY: 0,
                maxY: top,
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: top / 2,
                  getDrawingHorizontalLine: (_) => FlLine(color: context.palette.line, strokeWidth: 1),
                ),
                titlesData: const FlTitlesData(show: false),
                borderData: FlBorderData(show: false),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => context.palette.panel,
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItems: (spots) => [
                      for (final t in spots)
                        LineTooltipItem(format(t.y), TextStyle(color: t.bar.color, fontSize: 11)),
                    ],
                  ),
                ),
                lineBarsData: [
                  for (final s in series)
                    LineChartBarData(
                      // right-aligned: the newest reading sits at the right edge
                      spots: [
                        for (var i = 0; i < s.values.length; i++)
                          FlSpot((historyLength - s.values.length + i).toDouble(), s.values[i].clamp(0.0, top).toDouble()),
                      ],
                      color: s.color,
                      barWidth: 2,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [s.color.withValues(alpha: 0.3), s.color.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                ],
              ),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            ),
          ),
        ],
      ),
    );
  }
}

