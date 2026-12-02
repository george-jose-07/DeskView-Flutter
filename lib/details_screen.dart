import 'package:flutter/material.dart';
import 'info_client.dart';

String? _s(dynamic v) {
  if (v == null) return null;
  final t = v.toString().trim();
  return t.isEmpty ? null : t;
}

String? _join(List<dynamic> parts, [String sep = " "]) {
  final text = parts.map(_s).whereType<String>().join(sep);
  return text.isEmpty ? null : text;
}

Map<String, dynamic> _m(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> _ml(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

String _cache(num kb) =>
    kb >= 1024 ? "${(kb / 1024).toStringAsFixed(kb % 1024 == 0 ? 0 : 1)} MB" : "$kb KB";

class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key});

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  final _client = InfoClient();
  Map<String, dynamic>? _data;
  String _error = "";
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool fresh = false}) async {
    setState(() {
      _loading = true;
      _error = "";
    });
    try {
      if (!_client.isReady) await _client.open();
      final reply = await _client.ask(
        "device",
        args: {"fresh": fresh},
        timeout: const Duration(seconds: 60),
      );
      if (!mounted) return;
      setState(() {
        _data = _m(reply["data"]);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = "$e";
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  List<Widget> _sections(Map<String, dynamic> d) {
    final sys = _m(d["system"]);
    final cpu = d["cpu"] is Map ? _m(d["cpu"]) : null;
    final gpus = _ml(d["gpus"]);
    final ram = _m(d["ram"]);
    final sticks = _ml(ram["sticks"]);
    final disks = _ml(d["disks"]);
    final board = _m(d["board"]);
    final bios = _m(d["bios"]);

    final widgets = <Widget>[];

    widgets.add(_Section(
      icon: Icons.laptop,
      title: "Computer",
      children: [
        _Line("Model", _join([sys["maker"], sys["model"]])),
        _Line("Type", _s(sys["type"])),
        _Line("Windows", _s(sys["os"])),
        _Line("Version", _join([_s(sys["os_version"]),
          sys["os_build"] != null ? "(build ${sys["os_build"]})" : null])),
        _Line("Architecture", _s(sys["os_arch"])),
        _Line("Installed", _s(sys["installed"])),
      ],
    ));

    if (cpu != null) {
      final mhz = cpu["max_mhz"] as num?;
      final l2 = cpu["l2_kb"] as num?;
      final l3 = cpu["l3_kb"] as num?;
      final sockets = (cpu["sockets"] as num?)?.toInt() ?? 1;
      final virt = cpu["virtualization"];
      widgets.add(_Section(
        icon: Icons.memory,
        title: "Processor",
        children: [
          _Line("Name", _s(cpu["name"])),
          _Line("Maker", _s(cpu["maker"])),
          _Line("Cores", "${cpu["cores"]} cores · ${cpu["threads"]} threads"
              "${sockets > 1 ? " · $sockets sockets" : ""}"),
          _Line("Speed", mhz != null ? "Up to ${(mhz / 1000).toStringAsFixed(2)} GHz" : null),
          _Line("Cache", _join([
            l2 != null ? "L2 ${_cache(l2)}" : null,
            l3 != null ? "L3 ${_cache(l3)}" : null,
          ], " · ")),
          _Line("Socket", _s(cpu["socket"])),
          _Line("Architecture", _s(cpu["arch"])),
          _Line("Virtualization", virt == true ? "On" : (virt == false ? "Off" : null)),
        ],
      ));
    }

    for (var i = 0; i < gpus.length; i++) {
      final g = gpus[i];
      final vram = g["vram_gb"] as num?;
      widgets.add(_Section(
        icon: Icons.videogame_asset,
        title: gpus.length > 1 ? "Graphics ${i + 1}" : "Graphics",
        children: [
          _Line("Name", _s(g["name"])),
          _Line("Memory", vram != null
              ? "$vram GB"
              : (g["vram_approx"] == true ? "4 GB or more" : null)),
          _Line("Driver", _join([_s(g["driver"]),
            g["driver_date"] != null ? "(${g["driver_date"]})" : null])),
          _Line("Display", _s(g["resolution"])),
        ],
      ));
    }

    widgets.add(_Section(
      icon: Icons.developer_board,
      title: "Memory",
      children: [
        _Line("Total", "${ram["total_gb"]} GB"),
        _Line("Type", _join([_s(ram["type"]),
          ram["mhz"] != null ? "${ram["mhz"]} MHz" : null])),
        _Line("Slots", ram["slots"] != null
            ? "${sticks.length} of ${ram["slots"]} used"
            : null),
        for (final s in sticks)
          _Line(
            _s(s["slot"]) ?? "Module",
            _join([
              "${s["gb"]} GB",
              _s(s["type"]),
              s["mhz"] != null ? "${s["mhz"]} MHz" : null,
              _s(s["form"]),
              _s(s["maker"]),
              _s(s["part"]),
            ], " · "),
          ),
      ],
    ));

    if (disks.isNotEmpty) {
      widgets.add(_Section(
        icon: Icons.storage,
        title: "Storage",
        children: [
          for (final disk in disks)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _s(disk["name"]) ?? "Disk",
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (_s(disk["health"]) != null) _HealthChip(health: _s(disk["health"])!),
                    ],
                  ),
                  Text(
                    _join([
                      "${disk["size_gb"]} GB",
                      _s(disk["kind"]),
                      _s(disk["firmware"]) != null ? "firmware ${disk["firmware"]}" : null,
                    ], " · ") ?? "",
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ));
    }

    widgets.add(_Section(
      icon: Icons.settings_input_component,
      title: "Motherboard and BIOS",
      children: [
        _Line("Board", _join([board["maker"], board["product"]])),
        _Line("BIOS", _join([bios["maker"], bios["version"]])),
        _Line("BIOS date", _s(bios["date"])),
      ],
    ));

    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("About this laptop"),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Read again",
            onPressed: _loading ? null : () => _load(fresh: true),
          ),
        ],
      ),
      body: _loading
          ? const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text("Reading the hardware details..."),
          ],
        ),
      )
          : _error.isNotEmpty
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _load(),
                child: const Text("Try again"),
              ),
            ],
          ),
        ),
      )
          : ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ..._sections(_data ?? {}),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              "Read at ${_data?["read_at"] ?? "-"}. The laptop reads these "
                  "details from Windows itself. Nothing here can run or change anything.",
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;

  const _Section({required this.icon, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String? value;
  const _Line(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    if (value == null || value!.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          Expanded(child: Text(value!)),
        ],
      ),
    );
  }
}

class _HealthChip extends StatelessWidget {
  final String health;
  const _HealthChip({required this.health});

  @override
  Widget build(BuildContext context) {
    final good = health.toLowerCase() == "healthy";
    final color = good ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(health, style: TextStyle(fontSize: 11, color: color)),
    );
  }
}