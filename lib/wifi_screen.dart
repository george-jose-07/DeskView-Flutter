import 'dart:async';
import 'package:flutter/material.dart';
import 'info_client.dart';
import 'info_widgets.dart';

Color _signalColor(double percent) {
  if (percent < 30) return Colors.red;
  if (percent < 60) return Colors.orange;
  return Colors.green;
}

String _rssiWord(double dbm) {
  if (dbm >= -50) return "Excellent";
  if (dbm >= -60) return "Very good";
  if (dbm >= -70) return "Good";
  if (dbm >= -80) return "Weak";
  return "Very weak";
}

String? _generation(String? radio, String? band) {
  if (radio == null) return null;
  final r = radio.toLowerCase();
  final is6 = (band ?? '').startsWith('6');
  if (r.endsWith('be')) return '$radio (Wi-Fi 7)';
  if (r.endsWith('ax')) return '$radio (${is6 ? 'Wi-Fi 6E' : 'Wi-Fi 6'})';
  if (r.endsWith('ac')) return '$radio (Wi-Fi 5)';
  if (r.endsWith('n')) return '$radio (Wi-Fi 4)';
  return radio;
}

String _mbps(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);

class WifiScreen extends StatefulWidget {
  const WifiScreen({super.key});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  static const int maxPoints = 60;

  final _client = InfoClient();
  Timer? _timer;
  bool _polling = false;

  Map<String, dynamic>? _conn;
  final List<double> _signal = [];
  String _error = "";

  Map<String, dynamic>? _quality;
  bool _checking = false;
  String _qualityError = "";

  Map<String, dynamic>? _scan;
  bool _scanning = false;
  String _scanError = "";

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await _client.open();
      await _poll();
      _timer = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
      _runQuality(); // one quality check when the screen opens
    } catch (e) {
      if (mounted) setState(() => _error = "$e");
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_polling || !_client.isReady) return;
    _polling = true;
    try {
      final reply = await _client.ask("wifi", timeout: const Duration(seconds: 15));
      final data = asMap(reply["data"]);
      if (!mounted) return;
      setState(() {
        _conn = data;
        _error = "";
        final s = numOrNull(data["signal_percent"]);
        if (s != null) {
          _signal.add(s);
          if (_signal.length > maxPoints) _signal.removeAt(0);
        }
      });
    } catch (e) {
      if (mounted && _conn == null) setState(() => _error = "$e");
    } finally {
      _polling = false;
    }
  }

  Future<void> _runQuality() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _qualityError = "";
    });
    try {
      final reply = await _client.ask("wifi_quality", timeout: const Duration(seconds: 45));
      if (!mounted) return;
      setState(() => _quality = asMap(reply["data"]));
    } catch (e) {
      if (mounted) setState(() => _qualityError = "$e");
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _runScan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _scanError = "";
    });
    try {
      final reply = await _client.ask("wifi_scan", timeout: const Duration(seconds: 30));
      if (!mounted) return;
      setState(() => _scan = asMap(reply["data"]));
    } catch (e) {
      if (mounted) setState(() => _scanError = "$e");
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // ---------- connection ----------

  Widget _connectionCard() {
    final c = _conn;
    if (c == null) {
      if (_error.isNotEmpty) {
        return InfoSection(
          icon: Icons.wifi,
          title: "Connection",
          children: [Text(_error)],
        );
      }
      return const InfoSection(
        icon: Icons.wifi,
        title: "Connection",
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text("Reading the Wi-Fi details..."),
            ],
          ),
        ],
      );
    }

    final dnsList = (c["dns"] is List)
        ? (c["dns"] as List).map((e) => e.toString()).join(", ")
        : null;

    if (c["connected"] != true) {
      return InfoSection(
        icon: Icons.wifi_off,
        title: "Connection",
        children: [
          const Text("The laptop isn't connected to Wi-Fi."),
          const SizedBox(height: 6),
          InfoLine("Adapter", infoStr(c["adapter"])),
          InfoLine("Laptop", infoStr(c["local_ip"])),
          InfoLine("Router", infoStr(c["router_ip"])),
          InfoLine("DNS", infoStr(dnsList)),
        ],
      );
    }

    final signal = numOrNull(c["signal_percent"]) ?? 0;
    final rssi = numOrNull(c["rssi_dbm"]);
    final rx = numOrNull(c["rx_mbps"]);
    final tx = numOrNull(c["tx_mbps"]);
    final band = infoStr(c["band"]);
    final channel = c["channel"];
    var bandText = band;
    if (band != null && channel != null) bandText = "$band · channel $channel";
    final security = [infoStr(c["auth"]), infoStr(c["cipher"])]
        .whereType<String>()
        .join(" · ");

    return InfoSection(
      icon: Icons.wifi,
      title: infoStr(c["ssid"]) ?? "Connection",
      children: [
        Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: (signal / 100).clamp(0.0, 1.0).toDouble(),
                color: _signalColor(signal),
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              "${signal.round()}%",
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 56,
          width: double.infinity,
          child: CustomPaint(
            painter: _SparkPainter(
              values: _signal,
              color: _signalColor(signal),
              grid: Colors.grey.withValues(alpha: 0.3),
            ),
          ),
        ),
        const Text("Signal over the last few minutes", style: TextStyle(fontSize: 11)),
        const SizedBox(height: 8),
        InfoLine("Strength", rssi == null ? null : "${rssi.round()} dBm · ${_rssiWord(rssi)}"),
        InfoLine("Band", bandText),
        InfoLine("Standard", _generation(infoStr(c["radio"]), band)),
        InfoLine(
          "Link speed",
          (rx == null && tx == null)
              ? null
              : "↓ ${rx == null ? '-' : _mbps(rx)}  ↑ ${tx == null ? '-' : _mbps(tx)} Mbps",
        ),
        InfoLine("Security", security.isEmpty ? null : security),
        InfoLine("Router (AP)", infoStr(c["bssid"])),
        InfoLine("Adapter", infoStr(c["adapter"])),
        InfoLine("Laptop", infoStr(c["local_ip"])),
        InfoLine("Router", infoStr(c["router_ip"])),
        InfoLine("DNS", infoStr(dnsList)),
      ],
    );
  }

  // ---------- connection quality ----------

  Widget _pingTile(String title, Map<String, dynamic>? ping) {
    if (ping == null) return InfoLine(title, "Not tested");
    final received = (ping["received"] as num?)?.toInt() ?? 0;
    if (received == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text("$title: no answer", style: const TextStyle(color: Colors.red)),
      );
    }
    final avg = numOrNull(ping["avg_ms"]) ?? 0;
    final loss = numOrNull(ping["loss_pct"]) ?? 0;
    final jitter = numOrNull(ping["jitter_ms"]) ?? 0;
    final color = (loss >= 15 || avg > 150)
        ? Colors.red
        : ((loss >= 3 || avg > 50) ? Colors.orange : Colors.green);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 18,
            children: [
              Text("Response ${avg.toStringAsFixed(avg >= 10 ? 0 : 1)} ms",
                  style: TextStyle(color: color, fontWeight: FontWeight.w700)),
              Text("Jitter ${jitter.toStringAsFixed(1)} ms"),
              Text("Lost ${loss.round()}%"),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _qualityResults(Map<String, dynamic> q) {
    final verdict = asMap(q["verdict"]);
    final level = (verdict["level"] ?? "good").toString();
    final color = level == "bad"
        ? Colors.red
        : (level == "warn" ? Colors.orange : Colors.green);
    final messages = (verdict["messages"] is List)
        ? (verdict["messages"] as List).map((e) => e.toString()).toList()
        : <String>[];
    final dns = asMapList(q["dns"]);

    return [
      const SizedBox(height: 10),
      for (final m in messages)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(level == "good" ? Icons.check_circle : Icons.warning_amber,
                  size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(m)),
            ],
          ),
        ),
      _pingTile("To your router", q["router"] is Map ? asMap(q["router"]) : null),
      _pingTile("To the internet (${q["internet_ip"]})", asMap(q["internet"])),
      const SizedBox(height: 8),
      for (final d in dns)
        InfoLine(
          "DNS ${d["server"]}",
          numOrNull(d["ms"]) == null ? "no answer" : "${numOrNull(d["ms"])!.round()} ms",
        ),
      Text("Checked at ${q["read_at"] ?? "-"}", style: const TextStyle(fontSize: 11)),
    ];
  }

  Widget _qualityCard() {
    return InfoSection(
      icon: Icons.speed,
      title: "Connection quality",
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _checking
                    ? "Testing for about 10 seconds..."
                    : "Pings your router and the internet, and times a DNS lookup.",
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: (_checking || !_client.isReady) ? null : _runQuality,
              child: Text(_quality == null ? "Check" : "Check again"),
            ),
          ],
        ),
        if (_checking)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(),
          ),
        if (_qualityError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_qualityError, style: const TextStyle(color: Colors.red)),
          ),
        if (_quality != null) ..._qualityResults(_quality!),
      ],
    );
  }

  // ---------- nearby networks ----------

  Widget _networkRow(Map<String, dynamic> n) {
    final signal = numOrNull(n["signal"]) ?? 0;
    final connected = n["connected"] == true;
    final channel = n["channel"];
    final details = [
      infoStr(n["band"]),
      channel != null ? "channel $channel" : null,
      infoStr(n["auth"]),
    ].whereType<String>().join(" · ");
    final name = infoStr(n["ssid"]) ?? "";

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.wifi, color: _signalColor(signal)),
      title: Text(
        connected ? "$name (connected)" : name,
        style: TextStyle(fontWeight: connected ? FontWeight.w700 : FontWeight.w400),
      ),
      subtitle: Text(details),
      trailing: Text("${signal.round()}%"),
    );
  }

  Widget _nearbyCard() {
    final scan = _scan;
    final networks = scan == null ? <Map<String, dynamic>>[] : asMapList(scan["networks"]);
    final advice = (scan != null && scan["advice"] is Map) ? asMap(scan["advice"]) : null;

    return InfoSection(
      icon: Icons.wifi_find,
      title: "Nearby networks",
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                scan == null
                    ? "Lists the networks the laptop can see."
                    : "${scan["total"] ?? networks.length} found, read at ${scan["read_at"] ?? "-"}",
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: (_scanning || !_client.isReady) ? null : _runScan,
              child: Text(scan == null ? "Scan" : "Scan again"),
            ),
          ],
        ),
        if (_scanning)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(),
          ),
        if (_scanError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_scanError, style: const TextStyle(color: Colors.red)),
          ),
        if (advice != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.blue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("${advice["message"]}"),
                const SizedBox(height: 4),
                const Text(
                  "Changing a channel is done in your router's settings. "
                      "DeskView only shows information.",
                  style: TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        for (final n in networks) _networkRow(n),
        if (scan != null && networks.isEmpty) const Text("No networks were found."),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Wi-Fi")),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _connectionCard(),
          const SizedBox(height: 12),
          _qualityCard(),
          const SizedBox(height: 12),
          _nearbyCard(),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              "The laptop reads this from Windows itself. Nothing here can run or change anything.",
              style: TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final Color grid;

  _SparkPainter({required this.values, required this.color, required this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = size.height * (1 - f);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (values.length < 2) return;

    const total = _WifiScreenState.maxPoints;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * (total - values.length + i) / (total - 1); // newest on the right
      final y = size.height * (1 - (values[i] / 100).clamp(0.0, 1.0).toDouble());
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) => true;
}