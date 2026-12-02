import 'dart:math';
import 'package:deskview/details_screen.dart';
import 'package:flutter/material.dart';
import 'files_screen.dart';
import 'rtc_service.dart';
import 'screen_webrtc.dart';
import 'wifi_screen.dart';

// ---------- small helpers ----------

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.replaceAll('%', '').trim()) ?? 0;
}

double? _numOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

Color _levelColor(double percent) {
  if (percent < 60) return Colors.green;
  if (percent < 85) return Colors.orange;
  return Colors.red;
}

String _gb(double v) => v.toStringAsFixed(v >= 100 ? 0 : 1);

String _speed(double bytesPerSecond) {
  const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
  var v = bytesPerSecond;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 || i == 0 ? 0 : 1)} ${units[i]}';
}

String _uptime(int seconds) {
  final d = seconds ~/ 86400;
  final h = (seconds % 86400) ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (d > 0) return '${d}d ${h}h';
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}

Map<String, dynamic> _asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> _asMapList(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

// ---------- screen ----------

class DashboardScreen extends StatefulWidget {
  final String deviceId;
  final String deviceName;

  const DashboardScreen({
    super.key,
    required this.deviceId,
    required this.deviceName,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final rtc = RtcService.instance;

  static const int maxPoints = 60;
  final List<double> cpuHistory = [];
  final List<double> ramHistory = [];
  final List<double> gpuHistory = [];
  final List<double> downHistory = [];
  final List<double> upHistory = [];

  @override
  void initState() {
    super.initState();
    rtc.stats.addListener(_recordHistory);
    _start();
  }

  Future<void> _start() async {
    await rtc.selectDevice(widget.deviceId);
    await rtc.connect();
  }

  void _push(List<double> list, double value) {
    list.add(value);
    if (list.length > maxPoints) list.removeAt(0);
  }

  // Keeps the last readings for the charts. The screen redraws on its own
  // when new stats arrive, so nothing else is needed here.
  void _recordHistory() {
    final s = rtc.stats.value;
    if (s == null) return;
    _push(cpuHistory, _num(s['cpu_percent']));
    _push(ramHistory, _num(s['ram_percent']));
    _push(gpuHistory, _num(s['gpu_percent']));
    _push(downHistory, _num(s['net_down_bps']));
    _push(upHistory, _num(s['net_up_bps']));
  }

  @override
  void dispose() {
    rtc.stats.removeListener(_recordHistory);
    rtc.disconnect(); // leaving this screen ends the connection
    super.dispose();
  }

  List<Widget> _statsWidgets(Map<String, dynamic> s) {
    final cpu = _num(s['cpu_percent']);
    final ram = _num(s['ram_percent']);
    final ramTotal = _num(s['ram_total_gb']);
    final disk = _num(s['disk_percent']);
    final diskTotal = _num(s['disk_total_gb']);
    final gpu = _num(s['gpu_percent']);
    final gpuName = (s['gpu_name'] ?? 'GPU').toString();

    final cores = s['cpu_cores'] is List
        ? (s['cpu_cores'] as List).map((e) => _num(e)).toList()
        : <double>[];
    final hw = _asMap(s['gpu_hw']);
    final drives = _asMapList(s['drives']);
    final topCpu = _asMapList(s['top_cpu']);
    final topRam = _asMapList(s['top_ram']);
    final battery = s['battery'] is Map ? _asMap(s['battery']) : null;
    final uptime = _numOrNull(s['uptime_s'])?.toInt();

    return [
      _TopStrip(uptimeSeconds: uptime, battery: battery),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _GaugeCard(
              title: "CPU",
              icon: Icons.memory,
              percent: cpu,
              detail: "${cores.length} threads",
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _GaugeCard(
              title: "RAM",
              icon: Icons.developer_board,
              percent: ram,
              detail: "${_gb(ramTotal * ram / 100)} of ${_gb(ramTotal)} GB",
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _GaugeCard(
              title: "GPU",
              icon: Icons.videogame_asset,
              percent: gpu,
              detail: gpuName,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _GaugeCard(
              title: "Disk (D:)",
              icon: Icons.storage,
              percent: disk,
              detail: "${_gb(diskTotal * disk / 100)} of ${_gb(diskTotal)} GB",
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _ChartCard(
        title: "Recent history",
        series: [cpuHistory, ramHistory, gpuHistory],
        colors: const [Colors.blue, Colors.purple, Colors.teal],
        labels: const ["CPU", "RAM", "GPU"],
        fixedMax: 100,
      ),
      if (cores.isNotEmpty) ...[
        const SizedBox(height: 12),
        _CoresCard(cores: cores),
      ],
      if (hw.isNotEmpty) ...[
        const SizedBox(height: 12),
        _GpuCard(name: gpuName, hw: hw),
      ],
      const SizedBox(height: 12),
      _ActivityCard(
        down: _num(s['net_down_bps']),
        up: _num(s['net_up_bps']),
        read: _num(s['disk_read_bps']),
        write: _num(s['disk_write_bps']),
      ),
      const SizedBox(height: 12),
      _ChartCard(
        title: "Network speed",
        series: [downHistory, upHistory],
        colors: const [Colors.blue, Colors.orange],
        labels: const ["Download", "Upload"],
        formatMax: _speed,
      ),
      if (topCpu.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ProcessCard(title: "Busiest programs (CPU)", items: topCpu, cpu: true),
      ],
      if (topRam.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ProcessCard(title: "Biggest programs (memory)", items: topRam, cpu: false),
      ],
      if (drives.isNotEmpty) ...[
        const SizedBox(height: 12),
        _DrivesCard(drives: drives),
      ],
      const SizedBox(height: 12),
      _WifiCard(wifi: s['wifi']),
      const SizedBox(height: 24),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.deviceName)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ValueListenableBuilder<String>(
            valueListenable: rtc.status,
            builder: (context, status, _) => _StatusRow(status: status),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ScreenWebRTCScreen()),
                  );
                },
                icon: const Icon(Icons.desktop_windows),
                label: const Text("Screen"),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const FilesScreen()),
                  );
                },
                icon: const Icon(Icons.folder),
                label: const Text("Files"),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DetailsScreen()),
                  );
                },
                icon: const Icon(Icons.info_outline),
                label: const Text("Details"),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const WifiScreen()),
                  );
                },
                icon: const Icon(Icons.wifi),
                label: const Text("Wi-Fi"),
              ),
              OutlinedButton.icon(
                onPressed: () => rtc.reconnect(),
                icon: const Icon(Icons.refresh),
                label: const Text("Reconnect"),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<Map<String, dynamic>?>(
            valueListenable: rtc.stats,
            builder: (context, stats, _) {
              if (stats == null) return const _WaitingCard();
              return Column(children: _statsWidgets(stats));
            },
          ),
        ],
      ),
    );
  }
}

// ---------- connection status ----------

class _StatusRow extends StatelessWidget {
  final String status;
  const _StatusRow({required this.status});

  Color get _color {
    final s = status.toLowerCase();
    if (s.startsWith('connected')) return Colors.green;
    if (s.contains('retrying') || s.contains('connecting') || s.contains('unstable')) {
      return Colors.orange;
    }
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(status)),
      ],
    );
  }
}

class _WaitingCard extends StatelessWidget {
  const _WaitingCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 16),
            Expanded(child: Text("Waiting for the first reading...")),
          ],
        ),
      ),
    );
  }
}

// ---------- uptime and battery ----------

class _TopStrip extends StatelessWidget {
  final int? uptimeSeconds;
  final Map<String, dynamic>? battery;

  const _TopStrip({required this.uptimeSeconds, required this.battery});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.schedule),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Running for", style: TextStyle(fontSize: 12)),
                      Text(
                        uptimeSeconds == null ? "-" : _uptime(uptimeSeconds!),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (battery != null) ...[
          const SizedBox(width: 12),
          Expanded(child: _BatteryCard(battery: battery!)),
        ],
      ],
    );
  }
}

class _BatteryCard extends StatelessWidget {
  final Map<String, dynamic> battery;
  const _BatteryCard({required this.battery});

  @override
  Widget build(BuildContext context) {
    final percent = _num(battery['percent']);
    final plugged = battery['plugged'] == true;
    final minutes = _numOrNull(battery['minutes_left'])?.toInt();

    String state;
    if (plugged) {
      state = percent >= 99 ? "Fully charged" : "Charging";
    } else {
      state = minutes != null ? "On battery · ${_uptime(minutes * 60)} left" : "On battery";
    }
    final color = (!plugged && percent <= 15)
        ? Colors.red
        : (!plugged && percent <= 30 ? Colors.orange : Colors.green);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(plugged ? Icons.battery_charging_full : Icons.battery_std, size: 20),
                const SizedBox(width: 8),
                Text("${percent.round()}%",
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (percent / 100).clamp(0.0, 1.0).toDouble(),
              color: color,
              minHeight: 5,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 6),
            Text(state, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

// ---------- gauge ----------

class _GaugeCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final double percent;
  final String detail;

  const _GaugeCard({
    required this.title,
    required this.icon,
    required this.percent,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final color = _levelColor(percent);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 110,
              height: 110,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GaugePainter(
                        fraction: (percent / 100).clamp(0.0, 1.0).toDouble(),
                        color: color,
                        track: Colors.grey.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                  Text(
                    "${percent.round()}%",
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 34, // same height on every card, even for a two-line GPU name
              child: Center(
                child: Text(
                  detail,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;

  _GaugePainter({required this.fraction, required this.color, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.11;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    const start = 0.75 * pi; // the arc starts at the lower left
    const sweep = 1.5 * pi;  // and covers three quarters of a circle

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, start, sweep, false, trackPaint);

    if (fraction > 0) {
      final valuePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color;
      canvas.drawArc(rect, start, sweep * fraction, false, valuePaint);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}

// ---------- history chart ----------

class _ChartCard extends StatelessWidget {
  final String title;
  final List<List<double>> series;
  final List<Color> colors;
  final List<String> labels;
  final double? fixedMax;                   // 100 for percentages; null = fit the data
  final String Function(double)? formatMax; // how to write the top of the scale

  const _ChartCard({
    required this.title,
    required this.series,
    required this.colors,
    required this.labels,
    this.fixedMax,
    this.formatMax,
  });

  @override
  Widget build(BuildContext context) {
    double scale;
    if (fixedMax != null) {
      scale = fixedMax!;
    } else {
      var m = 1.0;
      for (final s in series) {
        for (final v in s) {
          if (v > m) m = v;
        }
      }
      scale = m * 1.2;
    }
    final caption = fixedMax != null
        ? "Lines show 0-100%, newest on the right"
        : "Scale up to ${formatMax != null ? formatMax!(scale) : scale.toStringAsFixed(0)}, newest on the right";

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              children: [
                for (var i = 0; i < labels.length; i++)
                  _LegendDot(color: colors[i], label: labels[i]),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 140,
              width: double.infinity,
              child: CustomPaint(
                painter: _HistoryPainter(
                  series: series,
                  colors: colors,
                  scale: scale,
                  grid: Colors.grey.withValues(alpha: 0.3),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(caption, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

class _HistoryPainter extends CustomPainter {
  final List<List<double>> series;
  final List<Color> colors;
  final double scale;
  final Color grid;

  _HistoryPainter({
    required this.series,
    required this.colors,
    required this.scale,
    required this.grid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = size.height * (1 - f);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    const total = _DashboardScreenState.maxPoints;
    for (var s = 0; s < series.length; s++) {
      final data = series[s];
      if (data.length < 2) continue;

      final path = Path();
      for (var i = 0; i < data.length; i++) {
        // right-aligned: the newest reading sits at the right edge
        final x = size.width * (total - data.length + i) / (total - 1);
        final y = size.height * (1 - (data[i] / scale).clamp(0.0, 1.0).toDouble());
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[s]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  // The lists are updated in place, so always repaint when the screen rebuilds
  @override
  bool shouldRepaint(_HistoryPainter old) => true;
}

// ---------- one labelled reading ----------

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final double? fraction; // 0..1, draws a thin bar
  final Color? color;

  const _MetricTile({
    required this.label,
    required this.value,
    this.sub,
    this.fraction,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color),
        ),
        if (sub != null) Text(sub!, style: const TextStyle(fontSize: 11)),
        if (fraction != null) ...[
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: fraction!.clamp(0.0, 1.0).toDouble(),
            color: color,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
          ),
        ],
      ],
    );
  }
}

// ---------- CPU cores ----------

class _CoresCard extends StatelessWidget {
  final List<double> cores;
  const _CoresCard({required this.cores});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("CPU threads (${cores.length})",
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            SizedBox(
              height: 90,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final v in cores)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: max(0.03, v / 100).clamp(0.0, 1.0).toDouble(),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _levelColor(v),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            const Text("Each bar is one thread, 0-100%", style: TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

// ---------- GPU details ----------

class _GpuCard extends StatelessWidget {
  final String name;
  final Map<String, dynamic> hw;
  const _GpuCard({required this.name, required this.hw});

  @override
  Widget build(BuildContext context) {
    final temp = _numOrNull(hw['temp_c']);
    final tempLimit = _numOrNull(hw['temp_limit_c']);
    final power = _numOrNull(hw['power_w']);
    final powerLimit = _numOrNull(hw['power_limit_w']);
    final core = _numOrNull(hw['core_mhz']);
    final coreMax = _numOrNull(hw['core_max_mhz']);
    final mem = _numOrNull(hw['mem_mhz']);
    final memMax = _numOrNull(hw['mem_max_mhz']);
    final fan = _numOrNull(hw['fan_pct']);
    final vramUsed = _numOrNull(hw['vram_used_gb']);
    final vramTotal = _numOrNull(hw['vram_total_gb']);
    final throttle = (hw['throttle'] ?? '').toString();

    final tiles = <Widget>[];

    if (temp != null) {
      final ratio = temp / (tempLimit ?? 100);
      tiles.add(_MetricTile(
        label: "Temperature",
        value: "${temp.round()}°C",
        sub: tempLimit != null ? "slows down at ${tempLimit.round()}°C" : null,
        fraction: ratio,
        color: ratio < 0.7 ? Colors.green : (ratio < 0.9 ? Colors.orange : Colors.red),
      ));
    }
    if (power != null) {
      tiles.add(_MetricTile(
        label: "Power",
        value: "${power.toStringAsFixed(power >= 100 ? 0 : 1)} W",
        sub: powerLimit != null ? "of ${powerLimit.round()} W" : null,
        fraction: (powerLimit != null && powerLimit > 0) ? power / powerLimit : null,
        color: Colors.teal,
      ));
    }
    if (core != null) {
      tiles.add(_MetricTile(
        label: "Core clock",
        value: "${core.round()} MHz",
        sub: coreMax != null ? "up to ${coreMax.round()} MHz" : null,
        fraction: (coreMax != null && coreMax > 0) ? core / coreMax : null,
        color: Colors.teal,
      ));
    }
    if (mem != null) {
      tiles.add(_MetricTile(
        label: "Memory clock",
        value: "${mem.round()} MHz",
        sub: memMax != null ? "up to ${memMax.round()} MHz" : null,
        fraction: (memMax != null && memMax > 0) ? mem / memMax : null,
        color: Colors.teal,
      ));
    }
    if (vramUsed != null && vramTotal != null && vramTotal > 0) {
      final pct = vramUsed / vramTotal * 100;
      tiles.add(_MetricTile(
        label: "Video memory",
        value: "${_gb(vramUsed)} GB",
        sub: "of ${_gb(vramTotal)} GB",
        fraction: vramUsed / vramTotal,
        color: _levelColor(pct),
      ));
    }
    if (fan != null) {
      tiles.add(_MetricTile(
        label: "Fan",
        value: "${fan.round()}%",
        fraction: fan / 100,
        color: Colors.blueGrey,
      ));
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.videogame_asset, size: 18),
                const SizedBox(width: 6),
                const Text("Graphics card", style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 2),
            Text(name, style: const TextStyle(fontSize: 12)),
            if (throttle.isNotEmpty) ...[
              const SizedBox(height: 8),
              Chip(
                avatar: const Icon(Icons.warning_amber, size: 18, color: Colors.orange),
                label: Text("Slowed down: $throttle"),
              ),
            ],
            const SizedBox(height: 12),
            if (tiles.isEmpty)
              const Text("This graphics card doesn't report extra readings.")
            else
              LayoutBuilder(
                builder: (context, c) {
                  final w = (c.maxWidth - 12) / 2;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 14,
                    children: [for (final t in tiles) SizedBox(width: w, child: t)],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- network and disk speed ----------

class _ActivityCard extends StatelessWidget {
  final double down;
  final double up;
  final double read;
  final double write;

  const _ActivityCard({
    required this.down,
    required this.up,
    required this.read,
    required this.write,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Activity right now", style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: "Network download",
                    value: _speed(down),
                    color: Colors.blue,
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: "Network upload",
                    value: _speed(up),
                    color: Colors.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: "Disk read",
                    value: _speed(read),
                    color: Colors.teal,
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: "Disk write",
                    value: _speed(write),
                    color: Colors.purple,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- top programs ----------

class _ProcessCard extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> items;
  final bool cpu; // true: values are CPU %, false: values are MB of memory

  const _ProcessCard({required this.title, required this.items, required this.cpu});

  String _format(double v) {
    if (cpu) return "${v.toStringAsFixed(1)}%";
    return v >= 1024 ? "${(v / 1024).toStringAsFixed(1)} GB" : "${v.round()} MB";
  }

  @override
  Widget build(BuildContext context) {
    var biggest = 0.0;
    for (final i in items) {
      biggest = max(biggest, _num(i['value']));
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final i in items) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (i['name'] ?? '?').toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(_format(_num(i['value'])),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 3),
              LinearProgressIndicator(
                value: biggest > 0 ? (_num(i['value']) / biggest).clamp(0.0, 1.0).toDouble() : 0,
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------- drives ----------

class _DrivesCard extends StatelessWidget {
  final List<Map<String, dynamic>> drives;
  const _DrivesCard({required this.drives});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Drives", style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final d in drives) ...[
              Row(
                children: [
                  Text((d['name'] ?? '?').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "${_gb(_num(d['free_gb']))} GB free of ${_gb(_num(d['total_gb']))} GB",
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Text("${_num(d['percent']).round()}% used",
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: (_num(d['percent']) / 100).clamp(0.0, 1.0).toDouble(),
                color: _levelColor(_num(d['percent'])),
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------- Wi-Fi ----------

class _WifiCard extends StatelessWidget {
  final dynamic wifi;
  const _WifiCard({required this.wifi});

  @override
  Widget build(BuildContext context) {
    final Map w = wifi is Map ? wifi as Map : const {};
    final ssid = w['ssid']?.toString();
    final signal = _num(w['signal_percent']);
    final signalColor = signal < 30
        ? Colors.red
        : (signal < 60 ? Colors.orange : Colors.green);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ssid == null
            ? const Row(
          children: [
            Icon(Icons.wifi_off),
            SizedBox(width: 8),
            Text("The laptop isn't connected to Wi-Fi"),
          ],
        )
            : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.wifi, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    ssid,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text("${signal.round()}%"),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (signal / 100).clamp(0.0, 1.0).toDouble(),
              color: signalColor,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 8),
            Text(
              "Band ${w['band'] ?? '-'}  ·  Channel ${w['channel'] ?? '-'}",
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 2),
            Text(
              "Link speed  ↓ ${w['receive_rate_mbps'] ?? '-'}  ↑ ${w['transmit_rate_mbps'] ?? '-'} Mbps",
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}