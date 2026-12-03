import 'package:flutter/material.dart';
import 'app_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Settings")),
      body: ValueListenableBuilder<String>(
        valueListenable: ThemeController.choice,
        builder: (context, choice, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text("Theme", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              "Auto follows your phone: Light by day mode, Midnight in dark mode.",
              style: TextStyle(fontSize: 12, color: context.palette.muted),
            ),
            const SizedBox(height: 16),
            for (final name in [...palettes.keys, "auto"]) ...[
              _ThemeOption(name: name, selected: name == choice),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// One row, painted in the colours of the theme it selects
class _ThemeOption extends StatelessWidget {
  final String name;
  final bool selected;
  const _ThemeOption({required this.name, required this.selected});

  @override
  Widget build(BuildContext context) {
    final p = palettes[name] ??
        (MediaQuery.platformBrightnessOf(context) == Brightness.light
            ? palettes["light"]!
            : palettes["midnight"]!);
    final title = "${name[0].toUpperCase()}${name.substring(1)}";

    return Material(
      color: p.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? p.accent : p.line, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => ThemeController.select(name),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(title, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
              ),
              for (final c in [p.accent, p.good, p.warn, p.bad])
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.only(left: 6),
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                ),
              const SizedBox(width: 14),
              Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                color: selected ? p.accent : p.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
