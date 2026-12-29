import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/ui.dart';
import 'hardware_cards.dart';

String _uptime(int seconds) {
  final d = seconds ~/ 86400;
  final h = (seconds % 86400) ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (d > 0) return '${d}d ${h}h';
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}

class SystemTab extends StatelessWidget {
  final ValueNotifier<Map<String, dynamic>?> stats;
  final List<double> cpuHistory;
  final List<double> ramHistory;
  final List<double> gpuHistory;

  const SystemTab({
    super.key,
    required this.stats,
    required this.cpuHistory,
    required this.ramHistory,
    required this.gpuHistory,
  });

  List<Widget> _content(BuildContext context, Map<String, dynamic> s) {
    final p = context.palette;
    final cores = s['cpu_cores'] is List
        ? (s['cpu_cores'] as List).map(numOr0).toList()
        : <double>[];
    final drives = asMapList(s['drives']);
    final hw = asMap(s['gpu_hw']);
    final battery = s['battery'] is Map ? asMap(s['battery']) : null;
    final uptime = numOrNull(s['uptime_s'])?.toInt();
    final ramTotal = numOr0(s['ram_total_gb']);
    final ramUsed = ramTotal * numOr0(s['ram_percent']) / 100;
    final topCpu = asMapList(s['top_cpu']);
    final topRam = asMapList(s['top_ram']);

    String percent(double v) => "${v.round()}%";

    return [
      HardwareCards(stats: stats, cpuHistory: cpuHistory, ramHistory: ramHistory),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
        child: Row(
          children: [
            const Muted("Uptime"),
            const SizedBox(width: 24),
            Text(uptime == null ? "-" : _uptime(uptime)),
          ],
        ),
      ),
      if (topCpu.isNotEmpty || topRam.isNotEmpty) ...[
        const Divider(height: 1),
        _Section(
          title: "Top processes",
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Processes("by CPU", topCpu, cpu: true)),
              const SizedBox(width: 16),
              Expanded(child: _Processes("by RAM", topRam, cpu: false)),
            ],
          ),
        ),
      ],
    ];
  }

  static String? _unit(dynamic v, String unit) {
    final n = numOrNull(v);
    return n == null ? null : "${n.round()} $unit";
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: stats,
      builder: (context, s, _) {
        if (s == null) return const _SystemSkeleton();
        // The Animate wrapper keeps its state between readings, so the reveal
        // plays once when the data first appears and not on every update.
        return ListView(
          key: const PageStorageKey("system"),
          padding: const EdgeInsets.all(12),
          children: _content(context, s),
        ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.03, end: 0, curve: Curves.easeOut);
      },
    );
  }
}

/// Shimmering outline of the System tab, shown while waiting for a reading
class _SystemSkeleton extends StatelessWidget {
  const _SystemSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: "Waiting for the first reading",
    child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      children: const [
        SkeletonChartPanel(),
        SizedBox(height: 10),
        SkeletonChartPanel(),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 18),
          child: Skeleton(width: 120, height: 12),
        ),
        Divider(height: 1),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 14),
          child: SkeletonLines(count: 4),
        ),
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  final String title;
  final String? note;
  final Widget child;
  const _Section({required this.title, required this.child, this.note});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [TitleRow(title, note: note), child],
    ),
  );
}

class _BarRow extends StatelessWidget {
  final String name;
  final String note;
  final double fraction;
  final Color color;
  const _BarRow({
    required this.name,
    required this.note,
    required this.fraction,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: const TextStyle(fontSize: 13))),
            Muted(note),
          ],
        ),
        const SizedBox(height: 4),
        ThinBar(fraction: fraction, color: color),
      ],
    ),
  );
}

class _Processes extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> items;
  final bool cpu;
  const _Processes(this.title, this.items, {required this.cpu});

  String _format(double v) {
    if (cpu) return "${v.toStringAsFixed(1)}%";
    return v >= 1024 ? "${(v / 1024).toStringAsFixed(1)} GB" : "${v.round()} MB";
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Muted(title),
      for (final i in items)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  (i['name'] ?? '?').toString(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 4),
              Muted(_format(numOr0(i['value']))),
            ],
          ),
        ),
    ],
  );
}
