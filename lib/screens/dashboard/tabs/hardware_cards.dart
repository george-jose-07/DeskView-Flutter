import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/ui.dart';

/// Overview cards for the System tab. Tap one to see its details.
class HardwareCards extends StatefulWidget {
  final ValueListenable<Map<String, dynamic>?> stats;
  final List<double> cpuHistory, ramHistory;
  const HardwareCards({super.key, required this.stats, required this.cpuHistory, required this.ramHistory});

  @override
  State<HardwareCards> createState() => _HardwareCardsState();
}

class _HardwareCardsState extends State<HardwareCards> with AutomaticKeepAliveClientMixin {
  final _gpu = <String, List<double>>{};
  final _disk = <double>[];

  @override
  bool get wantKeepAlive => true; // keeps the graphs when you switch tabs
  DateTime _last = DateTime.now();
  late final Timer _tick;

  void _add(List<double> h, dynamic v) {
    h.add(numOr0(v).toDouble());
    if (h.length > 60) h.removeAt(0);
  }

  void _seen() {
    _last = DateTime.now();
    final s = widget.stats.value;
    if (s == null) return;
    _add(_disk, s['disk_percent']);
    for (final g in asMapList(s['gpus'])) {
      _add(_gpu.putIfAbsent('${g['id']}', () => []), g['use']);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.stats.addListener(_seen);
    _seen();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    widget.stats.removeListener(_seen);
    _tick.cancel();
    super.dispose();
  }

  void _open(String kind) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _Detail(kind, widget.stats, widget.cpuHistory, widget.ramHistory)));

  Widget _card(String kind, String title, String value, List<double> history) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => _open(kind),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Muted(title)), const Icon(Icons.chevron_right, size: 18)]),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(height: 40, child: CustomPaint(painter: _Spark(List.of(history), context.palette.series1))),
        ]),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.stats.value ?? {};
    final b = s['battery'] is Map ? asMap(s['battery']) : null;
    final gpu = _busiest(asMapList(s['gpus']));
    final cpu = numOr0(s['cpu_percent']).toDouble(), ram = numOr0(s['ram_percent']).toDouble();
    final age = DateTime.now().difference(_last).inSeconds;
    final warnings = [
      if (b != null && b['plugged'] != true && numOr0(b['percent']) <= 20) 'Battery is low',
      if (b != null && b['plugged'] == true && numOr0(b['percent']) >= 95) 'Battery is charged',
      if (cpu >= 90) 'CPU use is very high',
      if (ram >= 90) 'Memory is nearly full',
    ];
    Widget pair(Widget a, Widget c) => Row(crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: c)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Muted(age > 10 ? 'Readings are old: last update $age s ago' : 'Updated $age s ago'),
      ),
      for (final w in warnings)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(w, style: TextStyle(color: context.palette.bad, fontWeight: FontWeight.w600))),
      if (b != null)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open('battery'),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(child: _batteryRow(context, b)),
          ),
        ),
      pair(_card('cpu', 'CPU', '${cpu.round()}%', widget.cpuHistory),
          _card('gpu', 'Graphics', gpu == null ? '-' : '${numOr0(gpu['use']).round()}%', _gpu['${gpu?['id']}'] ?? const [])),
      pair(_card('ram', 'Memory', '${ram.round()}%', widget.ramHistory),
          _card('disk', 'Disk', '${numOr0(s['disk_percent']).round()}%', _disk)),
    ]);
  }
}

Widget _batteryRow(BuildContext context, Map<String, dynamic> b, {bool hint = true}) {
  final p = context.palette;
  final percent = numOr0(b['percent']).toDouble();
  final plugged = b['plugged'] == true;
  final remaining = numOr0(b['remaining']), full = numOr0(b['full']);
  final mw = numOr0(plugged ? b['charge'] : b['discharge']);
  final todo = plugged ? full - remaining : remaining;
  final min = mw > 0 && todo > 0 ? (todo / mw * 60).round() : null;

  Widget line(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(children: [
      Expanded(child: Muted(label)),
      Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    ]),
  );

  return Row(children: [
    SizedBox(
      width: 110,
      height: 110,
      child: CustomPaint(
        painter: _BatteryDial(percent / 100, percent <= 20 && !plugged ? p.bad : p.good, p.line),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${percent.round()}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            Muted(plugged ? 'Charging' : 'Battery', size: 11),
          ]),
        ),
      ),
    ),
    const SizedBox(width: 16),
    Expanded(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (remaining > 0) line('Remaining', '${(remaining / 1000).toStringAsFixed(1)} Wh'),
        if (full > 0) line('Full charge', '${(full / 1000).toStringAsFixed(1)} Wh'),
        if (min != null) line(plugged ? 'Until full' : 'Time left', '${min ~/ 60} h ${min % 60} min'),
        if (mw > 0) line(plugged ? 'Charging at' : 'Drawing', '${(mw / 1000).toStringAsFixed(1)} W'),
        if (hint) const Muted('Tap for details', size: 11),
      ]),
    ),
  ]);
}

/// A three-quarter ring, the same shape as the CPU dial at the top.
class _BatteryDial extends CustomPainter {
  final double fraction;
  final Color color, track;
  _BatteryDial(this.fraction, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(4.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    // starts bottom left and sweeps 270 degrees
    canvas.drawArc(rect, 2.356, 4.712, false, paint..color = track);
    if (fraction > 0) {
      canvas.drawArc(rect, 2.356, 4.712 * fraction.clamp(0.0, 1.0), false, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_BatteryDial old) => true;
}

Map<String, dynamic>? _busiest(List<Map<String, dynamic>> g) =>
    g.isEmpty ? null : g.reduce((a, b) => numOr0(b['use']) > numOr0(a['use']) ? b : a);

/// A small line graph of 0 to 100 percent.
class _Spark extends CustomPainter {
  final List<double> data;
  final Color color;
  _Spark(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    final step = size.width / 59;
    final line = Path();
    final start = size.width - step * (data.length - 1);
    for (var i = 0; i < data.length; i++) {
      final x = start + step * i;
      final y = size.height - size.height * (data[i].clamp(0, 100) / 100);
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(start, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(line, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Spark old) => true;
}

/// The desktop app's pill-shaped usage bar.
class _SegBar extends StatelessWidget {
  final double percent;
  final Color color;
  const _SegBar(this.percent, this.color);

  @override
  Widget build(BuildContext context) => Row(children: [
    for (var i = 0; i < 20; i++)
      Expanded(
        child: Container(
          height: 10,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
              color: i < (percent / 5).round() ? color : color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(5)),
        ),
      ),
  ]);
}

class _Detail extends StatefulWidget {
  final String kind;
  final ValueListenable<Map<String, dynamic>?> stats;
  final List<double> cpu, ram;
  const _Detail(this.kind, this.stats, this.cpu, this.ram);

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  final _gpu = <String, List<double>>{};

  void _update() {
    for (final g in asMapList(widget.stats.value?['gpus'])) {
      final h = _gpu.putIfAbsent('${g['id']}', () => []);
      h.add(numOr0(g['use']).toDouble());
      if (h.length > 60) h.removeAt(0);
    }
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.stats.addListener(_update);
    _update();
  }

  @override
  void dispose() {
    widget.stats.removeListener(_update);
    super.dispose();
  }

  Widget _box(List<Widget> c) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c)));

  Widget _chart(String title, List<double> data) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: ChartPanel(title: title, fixedMax: 100, format: (v) => '${v.round()}%',
        series: [Series('use', data, context.palette.series1)]),
  );

  String _gb(dynamic bytes) => '${(numOr0(bytes) / 1073741824).toStringAsFixed(1)} GB';
  String? _n(dynamic v, String unit, [double by = 1, int digits = 1]) {
    final x = numOrNull(v);
    return x == null || x <= 0 ? null : '${(x / by).toStringAsFixed(digits)} $unit';
  }

  Widget _top(String title, dynamic list, {required bool cpu}) => _box([
    Muted(title),
    for (final i in asMapList(list))
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: Text('${i['name'] ?? '?'}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          const SizedBox(width: 8),
          Muted(cpu
              ? '${numOr0(i['value']).toStringAsFixed(1)}%'
              : numOr0(i['value']) >= 1024
              ? '${(numOr0(i['value']) / 1024).toStringAsFixed(1)} GB'
              : '${numOr0(i['value']).round()} MB'),
        ]),
      ),
  ]);

  List<Widget> _content() {
    final s = widget.stats.value ?? {};
    switch (widget.kind) {
      case 'cpu':
        final cores = s['cpu_cores'] is List ? s['cpu_cores'] as List : const [];
        return [
          _chart('CPU', widget.cpu),
          _box([
            FieldGrid({'Current clock': _n(s['cpu_mhz'], 'GHz', 1000, 2), 'Threads': '${cores.length}'}),
            const SizedBox(height: 12),
            SizedBox(
              height: 60,
              child: Row(children: [
                for (final v in cores)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      color: context.palette.line,
                      alignment: Alignment.bottomCenter,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeOut,
                        height: (60 * numOr0(v) / 100).clamp(1.5, 60.0).toDouble(),
                        color: context.palette.level(numOr0(v).toDouble()),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
          _top('Top processes by CPU', s['top_cpu'], cpu: true),
        ];
      case 'gpu':
        final hw = asMap(s['gpu_hw']);
        return [
          for (final g in asMapList(s['gpus'])) ...[
            _chart('${g['name']}', _gpu['${g['id']}'] ?? []),
            _box([FieldGrid({'Dedicated memory': '${_gb(g['dedicated'])} of ${_gb(g['vram'])}', 'Shared memory': _gb(g['shared'])})]),
          ],
          if (hw.isNotEmpty)
            _box([
              const Muted('NVIDIA sensors'),
              const SizedBox(height: 8),
              FieldGrid({
                'Temperature': _n(hw['temp_c'], '°C', 1, 0),
                'Power': _n(hw['power_w'], 'W'),
                'Core clock': _n(hw['core_mhz'], 'MHz', 1, 0),
                'Memory clock': _n(hw['mem_mhz'], 'MHz', 1, 0),
              }),
            ]),
        ];
      case 'ram':
        return [
          _chart('Memory', widget.ram),
          _box([FieldGrid({'Installed': '${numOr0(s['ram_total_gb']).toStringAsFixed(1)} GB'}), const Muted('Speed, type and sticks are on the About tab.')]),
          _top('Top processes by memory', s['top_ram'], cpu: false),
        ];
      case 'disk':
        return [
          _box([FieldGrid({'Response time': numOrNull(s['disk_ms']) == null ? null : '${numOr0(s['disk_ms']).toStringAsFixed(1)} ms'})]),
          for (final d in asMapList(s['drives']))
            _box([
              Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Muted('${formatGb(numOr0(d['free_gb']))} GB free of ${formatGb(numOr0(d['total_gb']))} GB'),
              const SizedBox(height: 8),
              _SegBar(numOr0(d['percent']).toDouble(), context.palette.level(numOr0(d['percent']).toDouble())),
            ]),
        ];
      default:
        final b = asMap(s['battery']);
        final design = numOr0(b['design']), full = numOr0(b['full']);
        return [
          _box([
            _batteryRow(context, b, hint: false),
            const SizedBox(height: 14),
            FieldGrid({
              'When built': _n(design, 'Wh', 1000),
              'Health': design > 0 && full > 0 ? '${(full / design * 100).round()}%' : null,
              'Voltage': _n(b['mv'], 'V', 1000, 2),
              'Charge cycles': numOr0(b['cycles']) > 0 ? '${b['cycles']}' : null,
            }),
          ]),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(title: Text(const {'cpu': 'Processor', 'gpu': 'Graphics', 'ram': 'Memory', 'disk': 'Disk', 'battery': 'Battery'}[widget.kind]!)),
    body: ListView(padding: const EdgeInsets.all(12), children: _content()),
  );
}