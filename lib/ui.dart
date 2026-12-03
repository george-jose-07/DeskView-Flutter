import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'app_theme.dart';

// ---------- reading values ----------

double? numOrNull(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.replaceAll('%', '').trim());
}

double numOr0(dynamic v) => numOrNull(v) ?? 0;

String? infoStr(dynamic v) {
  if (v == null) return null;
  final t = v.toString().trim();
  return t.isEmpty ? null : t;
}

Map<String, dynamic> asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> asMapList(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

String formatGb(double v) => v.toStringAsFixed(v >= 100 ? 0 : 1);

String formatSpeed(double bytesPerSecond) {
  const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
  var v = bytesPerSecond;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 || i == 0 ? 0 : 1)} ${units[i]}';
}

// ---------- motion ----------

/// True when the phone asks for less motion (Android "Remove animations").
/// Looping effects such as the shimmer check this and stay still.
bool reduceMotion(BuildContext context) => MediaQuery.of(context).disableAnimations;

/// A grey placeholder that shimmers while the real content is loading
class Skeleton extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 4});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: p.line,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    if (reduceMotion(context)) return box;
    return box
        .animate(onPlay: (c) => c.repeat())
        .shimmer(duration: 1400.ms, color: p.muted.withValues(alpha: 0.4));
  }
}

/// A few skeleton text lines of different lengths
class SkeletonLines extends StatelessWidget {
  final int count;
  const SkeletonLines({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < count; i++)
        Padding(
          padding: EdgeInsets.only(bottom: i == count - 1 ? 0 : 10),
          child: Skeleton(width: i.isEven ? 180.0 : 120.0, height: 12),
        ),
    ],
  );
}

/// Stands in for a ChartPanel until the first reading arrives
class SkeletonChartPanel extends StatelessWidget {
  const SkeletonChartPanel({super.key});

  @override
  Widget build(BuildContext context) => const Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Skeleton(width: 70, height: 14),
        SizedBox(height: 8),
        Skeleton(width: 160, height: 11),
        SizedBox(height: 12),
        Skeleton(width: double.infinity, height: 80, radius: 6),
      ],
    ),
  );
}

// ---------- building blocks ----------

class Muted extends StatelessWidget {
  final String text;
  final double size;
  const Muted(this.text, {super.key, this.size = 12});

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: size, color: context.palette.muted));
}

class Panel extends StatelessWidget {
  final Widget child;
  const Panel({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// A title on the left and a short note on the right
class TitleRow extends StatelessWidget {
  final String title;
  final String? note;
  const TitleRow(this.title, {super.key, this.note});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (note != null) Muted(note!),
        ],
      ),
    );
  }
}

/// Fills in from empty the first time it appears, then glides to each new value
class ThinBar extends StatelessWidget {
  final double fraction; // 0..1
  final Color color;
  const ThinBar({super.key, required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: fraction.clamp(0.0, 1.0).toDouble()),
    duration: const Duration(milliseconds: 500),
    curve: Curves.easeOutCubic,
    builder: (context, value, _) => LinearProgressIndicator(
      value: value,
      color: color,
      backgroundColor: context.palette.line,
      minHeight: 4,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// A small value with its name underneath
class Field extends StatelessWidget {
  final String label;
  final String? value;
  const Field(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(value ?? "-"), Muted(label, size: 11)],
  );
}

/// Fields in two columns; empty ones are left out
class FieldGrid extends StatelessWidget {
  final Map<String, String?> fields;
  const FieldGrid(this.fields, {super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final e in fields.entries)
            if (e.value != null && e.value!.isNotEmpty)
              SizedBox(width: (box.maxWidth - 12) / 2, child: Field(e.key, e.value)),
        ],
      ),
    );
  }
}

/// Underlined text tabs for switching inside a page
class TextTabs extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  const TextTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: InkWell(
              onTap: () => onSelected(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: i == selected ? p.text : p.line, width: 2),
                  ),
                ),
                child: Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: i == selected ? p.text : p.muted,
                    fontWeight: i == selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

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
