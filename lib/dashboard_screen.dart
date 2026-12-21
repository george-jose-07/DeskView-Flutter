import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'about_tab.dart';
import 'app_theme.dart';
import 'clipboard_sync.dart';
import 'connecting_screen.dart';
import 'files_screen.dart';
import 'link_watch.dart';
import 'network_tab.dart';
import 'rtc_service.dart';
import 'screen_webrtc.dart';
import 'settings_screen.dart';
import 'summary_header.dart';
import 'system_tab.dart';
import 'ui.dart';

double _num(dynamic v) => numOr0(v);

/// How long the first connection may take before it counts as timed out
const _connectTimeout = Duration(seconds: 50); // leaves time to approve on the laptop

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

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  final rtc = RtcService.instance;
  final _clipboard = ClipboardSync();
  final _watch = LinkWatch(); // true when a working connection has dropped
  late final TabController _tabs = TabController(length: 3, vsync: this);

  final List<double> cpuHistory = [];
  final List<double> ramHistory = [];
  final List<double> gpuHistory = [];
  final List<double> downHistory = [];
  final List<double> upHistory = [];

  /// Becomes true when the first reading arrives. Until then the connecting
  /// screen is shown. It stays true afterwards: if the connection drops, the
  /// connection-lost screen is laid over the dashboard (see LinkGuard), so the
  /// tabs keep their state for when it comes back.
  bool _seen = false;

  Timer? _connectTimer;
  bool _timedOut = false; // no reading arrived within _connectTimeout
  String? _startError; // an error thrown while starting the connection

  @override
  void initState() {
    super.initState();
    rtc.stats.addListener(_recordHistory);
    _start();
    _clipboard.start();
  }

  void _armTimeout() {
    _connectTimer?.cancel();
    _connectTimer = Timer(_connectTimeout, () {
      if (mounted && !_seen) setState(() => _timedOut = true);
    });
  }

  Future<void> _start() async {
    _armTimeout();
    try {
      await rtc.selectDevice(widget.deviceId);
      await rtc.connect();
    } catch (e) {
      if (mounted && !_seen) setState(() => _startError = describeError(e));
    }
  }

  // "Try again" on the timeout or error screen
  Future<void> _retryConnect() async {
    setState(() {
      _timedOut = false;
      _startError = null;
    });
    _armTimeout();
    try {
      await Future.sync(() => rtc.reconnect());
    } catch (e) {
      if (mounted && !_seen) setState(() => _startError = describeError(e));
    }
  }

  void _push(List<double> list, double value) {
    list.add(value);
    if (list.length > historyLength) list.removeAt(0);
  }

  // Keeps the last readings for the charts. The screen redraws on its own
  // when new stats arrive, so nothing else is needed here.
  void _recordHistory() {
    final s = rtc.stats.value;
    if (s == null) return;
    if (!_seen && mounted) {
      _connectTimer?.cancel();
      setState(() => _seen = true);
    }
    _push(cpuHistory, _num(s['cpu_percent']));
    _push(ramHistory, _num(s['ram_percent']));
    final gpu = numOrNull(s['gpu_percent']);
    if (gpu != null) _push(gpuHistory, gpu);
    _push(downHistory, _num(s['net_down_bps']));
    _push(upHistory, _num(s['net_up_bps']));
  }

  @override
  void dispose() {
    rtc.stats.removeListener(_recordHistory);
    _clipboard.dispose();
    _connectTimer?.cancel();
    _watch.dispose(); // before disconnect(), so leaving doesn't count as "lost"
    _tabs.dispose();
    rtc.disconnect(); // leaving this screen ends the connection
    super.dispose();
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  PreferredSizeWidget _appBar() {
    return AppBar(
      titleSpacing: 0,
      title: ListenableBuilder(
        listenable: Listenable.merge([rtc.status, rtc.stats, _watch]),
        builder: (context, _) {
          final p = context.palette;
          final lost = _seen && _watch.value;
          var (message, color) = healthOf(p, rtc.status.value, rtc.stats.value);
          // "Connection unstable" is never shown as it is: a short blip reads
          // as a check, and one that lasts is a lost connection.
          if (message.contains("unstable")) {
            message = lost ? "Connection lost" : "Checking connection...";
            color = lost ? p.bad : p.warn;
          } else if (lost) {
            color = p.bad;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.circle, size: 10, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: color == p.good ? p.text : color,
                      ),
                    ),
                  ),
                ],
              ),
              Muted(widget.deviceName, size: 11),
            ],
          );
        },
      ),
      actions: [
        IconButton(
          onPressed: () => rtc.reconnect(),
          icon: const Icon(Icons.refresh),
          tooltip: "Reconnect",
        ),
        IconButton(
          onPressed: () => _open(const SettingsScreen()),
          icon: const Icon(Icons.tune),
          tooltip: "Settings",
        ),
      ],
    );
  }

  Widget _connecting() {
    return ListenableBuilder(
      key: const ValueKey('connecting'),
      listenable: rtc.status,
      builder: (context, _) => ConnectingView(
        deviceName: widget.deviceName,
        status: rtc.status.value,
        timedOut: _timedOut,
        errorText: _startError,
        onRetry: _retryConnect,
        onBack: () => Navigator.of(context).maybePop(),
      ),
    );
  }

  Widget _dashboard(AppPalette p) {
    return LinkGuard(
      key: const ValueKey('dashboard'),
      watch: _watch,
      deviceName: widget.deviceName,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            // hidden on short (sideways) screens so the tabs keep their room
            if (box.maxHeight >= 460)
              ValueListenableBuilder<Map<String, dynamic>?>(
                valueListenable: rtc.stats,
                builder: (context, s, _) => SummaryHeader(stats: s)
                    .animate()
                    .fadeIn(duration: 450.ms, delay: 150.ms)
                    .slideY(begin: -0.08, end: 0, curve: Curves.easeOut),
              ),
            TabBar(
              controller: _tabs,
              indicatorColor: p.text,
              labelColor: p.text,
              unselectedLabelColor: p.muted,
              dividerColor: p.line,
              tabs: const [
                Tab(text: "System"),
                Tab(text: "Network"),
                Tab(text: "About"),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  SystemTab(
                    stats: rtc.stats,
                    cpuHistory: cpuHistory,
                    ramHistory: ramHistory,
                    gpuHistory: gpuHistory,
                  ),
                  NetworkTab(
                    tabs: _tabs,
                    tabIndex: 1,
                    downHistory: downHistory,
                    upHistory: upHistory,
                  ),
                  const AboutTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: _appBar(),
      // dimmed and untappable until there is a working connection to use
      bottomNavigationBar: ValueListenableBuilder<bool>(
        valueListenable: _watch,
        builder: (context, lost, child) {
          final on = _seen && !lost;
          return IgnorePointer(
            ignoring: !on,
            child: AnimatedOpacity(
              opacity: on ? 1 : 0.35,
              duration: const Duration(milliseconds: 300),
              child: child,
            ),
          );
        },
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: _BottomAction(
                    icon: Icons.desktop_windows_outlined,
                    label: "View screen",
                    onTap: () => _open(const ScreenWebRTCScreen()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _BottomAction(
                    icon: Icons.folder_shared_outlined,
                    label: "Shared folders",
                    onTap: () => _open(const FilesScreen()),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        layoutBuilder: (current, previous) => Stack(
          fit: StackFit.expand,
          children: [...previous, if (current != null) current],
        ),
        child: _seen ? _dashboard(p) : _connecting(),
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _BottomAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: p.panel,
        foregroundColor: p.text,
        minimumSize: const Size.fromHeight(48),
      ),
    );
  }
}
