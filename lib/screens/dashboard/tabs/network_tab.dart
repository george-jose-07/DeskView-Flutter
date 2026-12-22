import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/theme/app_theme.dart';
import '../../../services/info_client.dart';
import '../../../services/rtc_service.dart';
import '../../../widgets/ui.dart';

String _rssiWord(double dbm) {
  if (dbm >= -50) return "Excellent";
  if (dbm >= -60) return "Very good";
  if (dbm >= -70) return "Good";
  if (dbm >= -80) return "Weak";
  return "Very weak";
}

class NetworkTab extends StatefulWidget {
  final TabController tabs;
  final int tabIndex;
  final List<double> downHistory;
  final List<double> upHistory;

  const NetworkTab({
    super.key,
    required this.tabs,
    required this.tabIndex,
    required this.downHistory,
    required this.upHistory,
  });

  @override
  State<NetworkTab> createState() => _NetworkTabState();
}

class _NetworkTabState extends State<NetworkTab> with AutomaticKeepAliveClientMixin {
  final _client = InfoClient();
  Timer? _timer;
  bool _polling = false;

  Map<String, dynamic>? _conn;
  int _section = 0; // Wi-Fi networks, Quality or Details
  String _error = "";

  Map<String, dynamic>? _quality;
  bool _checking = false;
  String _qualityError = "";

  Map<String, dynamic>? _scan;
  bool _scanning = false;
  String _scanError = "";

  final _rtc = RtcService.instance;
  bool _starting = false;

  @override
  bool get wantKeepAlive => true; // keeps results when you switch tabs

  @override
  void initState() {
    super.initState();
    _rtc.status.addListener(_onConnectionChange);
    _start();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_visible) return;
      if (_client.isReady) {
        _poll();
      } else if (_rtc.connected) {
        _start(); // an earlier attempt failed, so try again
      }
    });
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    setState(() => _error = "");
    try {
      await _client.open();
      if (!mounted) return;
      await _poll();
      if (!mounted) return;
      if (_quality == null) _runQuality(); // one quality check the first time
    } catch (e) {
      if (mounted) setState(() => _error = "$e");
    } finally {
      _starting = false;
    }
  }

  // Don't keep asking the laptop while another tab or screen is in front
  bool get _visible =>
      widget.tabs.index == widget.tabIndex && (ModalRoute.of(context)?.isCurrent ?? true);

  // The info channel dies with the connection, so open a new one after reconnecting
  void _onConnectionChange() {
    if (!_rtc.connected) {
      if (_client.isReady) {
        _client.close();
        if (mounted) setState(() {});
      }
    } else if (!_client.isReady) {
      _start();
    }
  }

  @override
  void dispose() {
    _rtc.status.removeListener(_onConnectionChange);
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

  // ---------- layout ----------

  Widget _connectionPanel() {
    final c = _conn;
    if (c == null) {
      if (_error.isEmpty) {
        return Semantics(
          label: "Reading the Wi-Fi details",
          child: const Panel(child: SkeletonLines(count: 3)),
        );
      }
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_error),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _start, child: const Text("Try again")),
          ],
        ),
      );
    }
    final connected = c["connected"] == true;
    final signal = numOrNull(c["signal_percent"]);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            connected ? (infoStr(c["ssid"]) ?? "Wi-Fi") : "Not connected to Wi-Fi",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (connected)
            Muted([
              if (signal != null) "signal ${signal.round()}%",
              if (infoStr(c["band"]) != null) infoStr(c["band"])!,
              if (c["channel"] != null) "ch ${c["channel"]}",
            ].join("   ")),
          const SizedBox(height: 4),
          Muted(infoStr(c["adapter"]) ?? ""),
          Muted("IP ${c["local_ip"] ?? '-'}   gateway ${c["router_ip"] ?? '-'}"),
        ],
      ),
    );
  }

  String _ping(dynamic raw) {
    final ping = asMap(raw);
    if (ping.isEmpty) return _checking ? "..." : "-";
    if (numOr0(ping["received"]) == 0) return "No answer";
    return "${numOr0(ping["avg_ms"]).round()} ms";
  }

  Widget _headline(String label, String value, {bool loading = false}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Muted(label, size: 11),
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Skeleton(width: 56, height: 20),
            )
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  Widget _headlines() {
    final link = numOrNull(_conn?["rx_mbps"]);
    final pinging = _checking && asMap(_quality?["router"]).isEmpty;
    final reading = _conn == null && _error.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
      child: Row(
        children: [
          _headline("Router ping", _ping(_quality?["router"]), loading: pinging),
          const SizedBox(width: 8),
          _headline("Internet ping", _ping(_quality?["internet"]), loading: pinging),
          const SizedBox(width: 8),
          _headline("Link speed", link == null ? "-" : "${link.round()} Mbps", loading: reading),
        ],
      ),
    );
  }

  Widget _traffic() {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: _rtc.stats,
      builder: (context, _, __) => ChartPanel(
        title: "Traffic",
        format: formatSpeed,
        series: [
          Series("↓", widget.downHistory, context.palette.good),
          Series("↑", widget.upHistory, context.palette.series2),
        ],
      ),
    );
  }

  Widget _action(String status, String button, bool busy, VoidCallback run) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Muted(status)),
            TextButton(
              onPressed: (busy || !_client.isReady) ? null : run,
              child: Text(button),
            ),
          ],
        ),
        if (busy) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }

  /// Placeholder rows shaped like the network list
  List<Widget> _networkSkeletons() => [
    for (var i = 0; i < 4; i++)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Skeleton(width: 8, height: 8, radius: 4),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Skeleton(width: 140, height: 14),
                  SizedBox(height: 5),
                  Skeleton(width: 200, height: 10),
                ],
              ),
            ),
            Skeleton(width: 28, height: 11),
          ],
        ),
      ),
  ];

  List<Widget> _networks() {
    final p = context.palette;
    final scan = _scan;
    final networks = asMapList(scan?["networks"]);
    final advice = asMap(scan?["advice"]);
    return [
      _action(
        scan == null
            ? "Networks the laptop can see"
            : "${scan["total"] ?? networks.length} found, checked ${scan["read_at"] ?? '-'}",
        "Scan now",
        _scanning,
        _runScan,
      ),
      if (_scanError.isNotEmpty) Text(_scanError, style: TextStyle(color: p.bad)),
      if (_scanning && scan == null) ..._networkSkeletons(),
      if (advice["message"] != null)
        Panel(child: Text("${advice["message"]}", style: const TextStyle(fontSize: 12))),
      if (scan != null && networks.isEmpty) const Muted("No networks were found."),
      for (final (i, n) in networks.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Icon(Icons.circle, size: 8, color: p.level(100 - numOr0(n["signal"]))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(infoStr(n["ssid"]) ?? "Hidden network"),
                    Muted([
                      infoStr(n["band"]),
                      n["channel"] != null ? "channel ${n["channel"]}" : null,
                      infoStr(n["auth"]),
                    ].whereType<String>().join("   "), size: 11),
                  ],
                ),
              ),
              if (n["connected"] == true)
                Text("connected  ", style: TextStyle(fontSize: 11, color: p.accent)),
              Muted("${numOr0(n["signal"]).round()}%"),
            ],
          ),
        )
            // the list reveals top to bottom once; later refreshes keep their place
            .animate()
            .fadeIn(duration: 250.ms, delay: (40 * (i < 10 ? i : 10)).ms)
            .slideX(begin: 0.04, end: 0, curve: Curves.easeOut),
    ];
  }

  List<Widget> _qualityList() {
    final p = context.palette;
    final q = _quality;
    final verdict = asMap(q?["verdict"]);
    final level = verdict["level"] ?? "good";
    final color = level == "bad" ? p.bad : (level == "warn" ? p.warn : p.good);
    final messages = verdict["messages"] is List ? verdict["messages"] as List : const [];

    String detail(dynamic raw) {
      final ping = asMap(raw);
      if (ping.isEmpty) return "Not tested";
      if (numOr0(ping["received"]) == 0) return "No answer";
      return "${numOr0(ping["avg_ms"]).round()} ms, jitter "
          "${numOr0(ping["jitter_ms"]).toStringAsFixed(1)} ms, "
          "lost ${numOr0(ping["loss_pct"]).round()}%";
    }

    return [
      _action(
        _checking ? "Testing for about 10 seconds..." : "Checked ${q?["read_at"] ?? '-'}",
        "Check again",
        _checking,
        _runQuality,
      ),
      if (_qualityError.isNotEmpty) Text(_qualityError, style: TextStyle(color: p.bad)),
      if (_checking && q == null)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: SkeletonLines(count: 4),
        ),
      if (q != null) ...[
        for (final m in messages)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text("$m", style: TextStyle(color: color)),
          ),
        Field("To your router", detail(q["router"])),
        const SizedBox(height: 10),
        Field("To the internet (${q["internet_ip"] ?? '-'})", detail(q["internet"])),
        for (final d in asMapList(q["dns"])) ...[
          const SizedBox(height: 10),
          Field(
            "DNS ${d["server"]}",
            numOrNull(d["ms"]) == null ? "No answer" : "${numOr0(d["ms"]).round()} ms",
          ),
        ],
      ],
    ];
  }

  List<Widget> _details() {
    final c = _conn ?? const <String, dynamic>{};
    final rssi = numOrNull(c["rssi_dbm"]);
    final dns = c["dns"] is List ? (c["dns"] as List).join(", ") : null;
    final security = [infoStr(c["auth"]), infoStr(c["cipher"])].whereType<String>().join(", ");
    return [
      const SizedBox(height: 12),
      FieldGrid({
        "Strength": rssi == null ? null : "${rssi.round()} dBm, ${_rssiWord(rssi)}",
        "Standard": infoStr(c["radio"]),
        "Receive rate": c["rx_mbps"] == null ? null : "${c["rx_mbps"]} Mbps",
        "Send rate": c["tx_mbps"] == null ? null : "${c["tx_mbps"]} Mbps",
        "Security": security,
        "Access point": infoStr(c["bssid"]),
        "DNS servers": dns,
      }),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      key: const PageStorageKey("network"),
      padding: const EdgeInsets.all(12),
      children: [
        _connectionPanel(),
        _headlines(),
        _traffic(),
        const SizedBox(height: 12),
        TextTabs(
          labels: const ["Networks", "Quality", "Details"],
          selected: _section,
          onSelected: (i) => setState(() => _section = i),
        ),
        const SizedBox(height: 4),
        ...switch (_section) {
          0 => _networks(),
          1 => _qualityList(),
          _ => _details(),
        },
      ],
    );
  }
}
