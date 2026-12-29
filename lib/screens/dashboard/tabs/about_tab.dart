import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/desk_loader.dart';
import '../../../services/info_client.dart';
import '../../../services/rtc_service.dart';
import '../../../widgets/ui.dart';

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

class AboutTab extends StatefulWidget {
  const AboutTab({super.key});

  @override
  State<AboutTab> createState() => _AboutTabState();
}

class _AboutTabState extends State<AboutTab> with AutomaticKeepAliveClientMixin {
  final _client = InfoClient();
  Map<String, dynamic>? _data;
  String _error = "";
  bool _loading = true;

  final _rtc = RtcService.instance;

  @override
  bool get wantKeepAlive => true; // read once, not on every tab switch

  @override
  void initState() {
    super.initState();
    _rtc.status.addListener(_onConnectionChange);
    _load();
  }

  // Drop the old channel with the connection; read again only if nothing was loaded
  void _onConnectionChange() {
    if (!_rtc.connected) {
      if (_client.isReady) _client.close();
    } else if (_data == null && !_loading) {
      _load();
    }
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
    _rtc.status.removeListener(_onConnectionChange);
    _client.close();
    super.dispose();
  }

  final _closed = <String>{};
  final _shown = <String>{};

  Widget _group(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)));

  String _text(dynamic v, [String pad = '']) {
    if (v is Map) return v.entries.map((e) => '\n$pad${e.key}: ${_text(e.value, '$pad  ')}').join();
    if (v is List) return v.map((e) => _text(e, '$pad  ')).join('\n');
    return '$v';
  }

  // MAC addresses stay hidden until tapped
  Widget _mac(String mac) => InkWell(
      onTap: () => setState(() => _shown.contains(mac) ? _shown.remove(mac) : _shown.add(mac)),
      child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Muted(_shown.contains(mac) ? 'MAC $mac' : 'MAC hidden, tap to show')));

  Widget _panel(String label, String? note, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _closed.contains(label) ? _closed.remove(label) : _closed.add(label)),
              child: Row(
                children: [
                  Expanded(child: Muted(label)),
                  if (note != null) Muted(note),
                  Icon(_closed.contains(label) ? Icons.expand_more : Icons.expand_less, size: 18),
                ],
              ),
            ),
            if (!_closed.contains(label)) ...[const SizedBox(height: 10), ...children],
          ],
        ),
      ),
    );
  }

  Widget _name(String? text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text ?? "-", style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  List<Widget> _sections(Map<String, dynamic> d) {
    final p = context.palette;
    final sys = _m(d["system"]);
    final cpu = d["cpu"] is Map ? _m(d["cpu"]) : null;
    final gpus = _ml(d["gpus"]);
    final ram = _m(d["ram"]);
    final sticks = _ml(ram["sticks"]);
    final disks = _ml(d["disks"]);
    final board = _m(d["board"]);
    final bios = _m(d["bios"]);

    final mhz = cpu?["max_mhz"] as num?;
    final l2 = cpu?["l2_kb"] as num?;
    final l3 = cpu?["l3_kb"] as num?;
    final threads = (cpu?["threads"] as num?)?.toInt() ?? 0;
    final virt = cpu?["virtualization"];
    final slots = (ram["slots"] as num?)?.toInt() ?? sticks.length;

    return [
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          icon: const Icon(Icons.copy, size: 16),
          label: const Text("Copy details"),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: _text(d)));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Details copied")));
          },
        ),
      ),
      _group("Computer"),
      _panel("Computer", _s(sys["type"]), [
        _name(_join([sys["maker"], sys["model"]])),
        FieldGrid({
          "Windows": _s(sys["os"]),
          "Version": _join([sys["os_version"],
            sys["os_build"] != null ? "(build ${sys["os_build"]})" : null]),
          "Architecture": _s(sys["os_arch"]),
          "Installed": _s(sys["installed"]),
        }),
      ]),
      _group("Performance"),
      if (cpu != null)
        _panel("Processor", "${cpu["cores"]} cores   $threads threads", [
          _name(_s(cpu["name"])),
          FieldGrid({
            "Top speed": mhz != null ? "${(mhz / 1000).toStringAsFixed(2)} GHz" : null,
            "Cache L2 / L3": _join([
              l2 != null ? _cache(l2) : null,
              l3 != null ? _cache(l3) : null,
            ], " / "),
            "Maker": _s(cpu["maker"]),
            "Socket": _s(cpu["socket"]),
            "Architecture": _s(cpu["arch"]),
            "Virtualization": virt == true ? "On" : (virt == false ? "Off" : null),
          }),
        ]),
      for (final g in gpus)
        _panel("Graphics", null, [
          _name(_s(g["name"])),
          FieldGrid({
            "Video memory": g["vram_gb"] != null
                ? "${g["vram_gb"]} GB"
                : (g["vram_approx"] == true ? "4 GB or more" : null),
            "Display": _s(g["resolution"]),
            "Driver": _join([g["driver"], g["driver_date"]], ", "),
          }),
        ]),
      _panel("Memory", _join(["${ram["total_gb"]} GB", ram["type"],
        ram["mhz"] != null ? "${ram["mhz"]} MHz" : null], "   "), [
        // one box per slot: filled ones show their size
        Row(
          children: [
            for (var i = 0; i < slots; i++)
              Expanded(
                child: Container(
                  height: 40,
                  margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i < sticks.length ? p.good.withValues(alpha: 0.18) : null,
                    border: Border.all(color: i < sticks.length ? p.good : p.line),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    i < sticks.length ? "${sticks[i]["gb"]} GB" : "Empty",
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
        for (final s in sticks)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Field(
              _s(s["slot"]) ?? "Module",
              _join([s["maker"], s["part"], s["form"]], "   "),
            ),
          ),
        ValueListenableBuilder<Map<String, dynamic>?>(
          valueListenable: _rtc.stats,
          builder: (context, live, _) {
            if (live == null) return const SizedBox.shrink();
            final total = numOr0(live["ram_total_gb"]);
            final used = numOr0(live["ram_percent"]);
            return Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(child: Muted("In use now")),
                      Text(
                        "${formatGb(total * used / 100)} of ${formatGb(total)} GB",
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ThinBar(fraction: used / 100, color: context.palette.level(used)),
                ],
              ),
            );
          },
        ),
      ]),
      _group("Connectivity"),
      for (final x in _ml(d["net"]))
        _panel("${x["type"]}", "${x["status"]}", [
          _name("${x["name"]}"),
          FieldGrid({"Link speed": _s(x["link"]), "IP address": _s(x["ip"]), "Driver": _s(x["driver"])}),
          if (_s(x["mac"]) != null) _mac("${x["mac"]}"),
        ]),
      if (_ml(d["bt"]).isNotEmpty)
        _panel("Bluetooth", null, [
          for (final x in _ml(d["bt"])) Text("${x["adapter"] == true ? "Adapter" : "Device"}: ${x["name"]} (${x["status"]})"),
        ]),
      _group("Storage"),
      if (disks.any((x) => x["rpm"] != null))
        _panel("Disk speed", null, [for (final x in disks) if (x["rpm"] != null) Text("${x["name"]}: ${x["rpm"]}")]),
      if (disks.isNotEmpty)
        _panel("Storage", null, [
          for (final disk in disks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Field(
                      _join([
                        "${disk["size_gb"]} GB",
                        disk["kind"],
                        disk["firmware"] != null ? "firmware ${disk["firmware"]}" : null,
                      ], "   ") ?? "",
                      _s(disk["name"]) ?? "Disk",
                    ),
                  ),
                  if (_s(disk["health"]) != null)
                    Text(
                      _s(disk["health"])!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _s(disk["health"])!.toLowerCase() == "healthy" ? p.good : p.warn,
                      ),
                    ),
                ],
              ),
            ),
        ]),
      _panel("Motherboard and BIOS", null, [
        FieldGrid({
          "Board": _join([board["maker"], board["product"]]),
          "BIOS": _join([bios["maker"], bios["version"]]),
          "BIOS date": _s(bios["date"]),
        }),
      ]),
    ];
  }

  // Plain text of everything above, for pasting somewhere else
  Future<void> _copy() async {
    final lines = <String>[];
    void walk(String name, dynamic v) {
      if (v is Map) {
        v.forEach((k, value) => walk(name.isEmpty ? "$k" : "$name.$k", value));
      } else if (v is List) {
        for (var i = 0; i < v.length; i++) {
          walk("$name.${i + 1}", v[i]);
        }
      } else if (v != null) {
        lines.add("$name: $v");
      }
    }

    walk("", _data);
    await Clipboard.setData(ClipboardData(text: lines.join("\n")));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text("Details copied")));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_loading) {
      return const Center(child: DeskLoader(label: "Reading the hardware details..."));
    }

    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => _load(), child: const Text("Try again")),
            ],
          ),
        ),
      );
    }

    return ListView(
      key: const PageStorageKey("about"),
      padding: const EdgeInsets.all(12),
      children: [
        // panels rise in one after another when the details first appear
        for (final (i, panel) in _sections(_data ?? {}).indexed)
          panel
              .animate()
              .fadeIn(duration: 300.ms, delay: (70 * (i < 6 ? i : 6)).ms)
              .slideY(begin: 0.05, end: 0, curve: Curves.easeOut),
        Muted("Read ${_data?["read_at"] ?? '-'}", size: 11),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _load(fresh: true),
                child: const Text("Rescan"),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(onPressed: _copy, child: const Text("Copy details")),
            ),
          ],
        ),
      ],
    );
  }
}
