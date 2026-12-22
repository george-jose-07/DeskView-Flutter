import 'glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../core/theme/app_theme.dart';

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
  Widget build(BuildContext context) => GlassCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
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
      minHeight: 6,
      borderRadius: BorderRadius.circular(3),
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
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Stack(children: [
        Positioned.fill(
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: Alignment(labels.length < 2 ? 0 : -1 + 2 * selected / (labels.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / labels.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(p.panel, p.accent, 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
        Row(children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: i == selected ? p.text : p.muted,
                      fontWeight: i == selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

