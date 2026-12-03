import 'package:flutter/material.dart';
import 'about_tab.dart';
import 'app_theme.dart';
import 'files_screen.dart';
import 'network_tab.dart';
import 'rtc_service.dart';
import 'screen_webrtc.dart';
import 'settings_screen.dart';
import 'summary_header.dart';
import 'system_tab.dart';
import 'ui.dart';

double _num(dynamic v) => numOr0(v);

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
  late final TabController _tabs = TabController(length: 3, vsync: this);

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
    if (list.length > historyLength) list.removeAt(0);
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
        listenable: Listenable.merge([rtc.status, rtc.stats]),
        builder: (context, _) {
          final (message, color) = healthOf(context.palette, rtc.status.value, rtc.stats.value);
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
                        color: color == context.palette.good ? context.palette.text : color,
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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: _appBar(),
      bottomNavigationBar: SafeArea(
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
      body: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            // hidden on short (sideways) screens so the tabs keep their room
            if (box.maxHeight >= 460)
              ValueListenableBuilder<Map<String, dynamic>?>(
                valueListenable: rtc.stats,
                builder: (context, s, _) => SummaryHeader(stats: s),
              ),
            TabBar(
              controller: _tabs,
              indicatorColor: p.text,
              labelColor: p.text,
              unselectedLabelColor: p.muted,
              dividerColor: p.line,
              tabs: const [Tab(text: "System"), Tab(text: "Network"), Tab(text: "About")],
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
}

class _BottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _BottomAction({required this.icon, required this.label, required this.onTap});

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
