import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/ui.dart';

/// One sentence about the laptop's health, and the colour that goes with it
(String, Color) healthOf(AppPalette p, String status, Map<String, dynamic>? s) {
  if (status != "Connected" || s == null) {
    return (status == "Connected" ? "Waiting for readings" : status, p.warn);
  }
  final ram = numOr0(s["ram_percent"]);
  final cpu = numOr0(s["cpu_percent"]);
  final disk = numOr0(s["disk_percent"]);
  if (ram >= 85) return ("High memory ${ram.round()}%", p.warn);
  if (cpu >= 85) return ("High processor use ${cpu.round()}%", p.warn);
  if (disk >= 90) return ("Disk almost full ${disk.round()}%", p.warn);
  return ("All systems normal", p.good);
}

/// CPU dial, GPU / RAM / disk rows and the network speeds. Stays above the tabs.
class SummaryHeader extends StatelessWidget {
  final Map<String, dynamic>? stats;
  const SummaryHeader({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = stats ?? const <String, dynamic>{};
    final has = stats != null;
    final cpu = numOr0(s["cpu_percent"]);
    final top = asMapList(s["top_cpu"]);
    final hw = asMap(s["gpu_hw"]);
    final gpuPct = numOrNull(s["gpu_percent"]);
    final wifi = asMap(s["wifi"]);
    final vram = numOrNull(hw["vram_used_gb"]);
    final ramTotal = numOr0(s["ram_total_gb"]);
    final ram = numOr0(s["ram_percent"]);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 112,
                child: Column(
                  children: [
                    SizedBox(
                      width: 108,
                      height: 108,
                      child: CustomPaint(
                        painter: _DialPainter(cpu / 100, p.level(cpu), p.line),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                has ? "${cpu.round()}%" : "-",
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  color: p.level(cpu),
                                ),
                              ),
                              const Muted("CPU", size: 11),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      top.isEmpty ? "" : (top.first["name"] ?? "").toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    _Meter(
                      "GPU",
                      vram != null
                          ? "VRAM ${formatGb(vram)} GB"
                          : (has && gpuPct == null ? "not available" : ""),
                      has ? gpuPct : null,
                    ),
                    _Meter(
                      "RAM",
                      has ? "${formatGb(ramTotal * ram / 100)} of ${formatGb(ramTotal)} GB" : "",
                      has ? ram : null,
                    ),
                    _Meter(
                      "Disk ${s["disk_name"] ?? ""}".trim(),
                      has
                          ? "R ${formatSpeed(numOr0(s["disk_read_bps"]))}  "
                              "W ${formatSpeed(numOr0(s["disk_write_bps"]))}"
                          : "",
                      has ? numOr0(s["disk_percent"]) : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 17),
          Row(
            children: [
              Text("↓ ${formatSpeed(numOr0(s["net_down_bps"]))}",
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 18),
              Text("↑ ${formatSpeed(numOr0(s["net_up_bps"]))}",
                  style: const TextStyle(fontSize: 12)),
              const Spacer(),
              Muted("Wi-Fi ${wifi["receive_rate_mbps"] ?? '-'} Mbps"),
            ],
          ),
        ],
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  final String name;
  final String detail;
  final double? percent;
  const _Meter(this.name, this.detail, this.percent);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final value = percent ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(name, style: const TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: p.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ThinBar(fraction: value / 100, color: p.level(value)),
              ],
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              percent == null ? "-" : "${value.round()}%",
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: value >= 85 ? p.bad : p.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;
  _DialPainter(this.fraction, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0.75 * pi, 1.5 * pi, false, paint..color = track);
    if (fraction > 0) {
      canvas.drawArc(rect, 0.75 * pi, 1.5 * pi * fraction.clamp(0.0, 1.0), false,
          paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}
