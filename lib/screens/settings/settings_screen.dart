import '../../widgets/glass.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../account/account_screen.dart';
import '../../core/theme/app_theme.dart';
import '../../services/app_cache.dart';
import '../../services/phone_name.dart';
import '../../services/rtc_service.dart';
import '../files/file_views.dart' show sizeText;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _deviceName; // null while it is being read
  int? _cacheBytes; // null while counting or clearing

  @override
  void initState() {
    super.initState();
    _loadName();
    _loadCacheSize();
  }

  Future<void> _loadName() async {
    final name = await loadPhoneName();
    if (mounted) setState(() => _deviceName = name);
  }

  String _shownName(User? user) {
    final name = (user?.displayName ?? '').trim();
    if (name.isNotEmpty) return name;
    final email = user?.email ?? '';
    return email.contains('@') ? email.split('@').first : 'Your account';
  }

  Future<void> _openAccount() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AccountScreen()),
    );
    if (mounted) setState(() {}); // the name may have been changed there
  }

  // ---------- device name ----------

  Future<void> _renameDevice() async {
    final controller = TextEditingController(text: _deviceName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Name of this phone"),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(hintText: "e.g. George's phone"),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text("Save"),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;

    await savePhoneName(name);
    await _loadName();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Your laptop will show this phone as "$_deviceName" '
          'the next time you connect.'),
    ));
  }

  // ---------- cache ----------

  Future<void> _loadCacheSize() async {
    final bytes = await AppCache.size();
    if (mounted) setState(() => _cacheBytes = bytes);
  }

  Future<void> _clearCache() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Clear cache?"),
        content: const Text("Temporary copies and previews will be deleted. "
            "Files you saved to your phone are not touched."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Clear")),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    setState(() => _cacheBytes = null);
    var message = "Cache cleared";
    try {
      await AppCache.clear();
    } catch (e) {
      message = "Could not clear the cache: $e";
    }
    await _loadCacheSize();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------- log out ----------

  Future<void> _logOut() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Log out?"),
        content: const Text("You'll need to log in again to reach your laptops."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Log out")),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    await RtcService.instance.disconnect();
    if (!mounted) return;
    // main.dart switches to the login screen on its own once signed out, but
    // screens opened on top of it (like this one) would stay, so clear them first
    Navigator.of(context).popUntil((route) => route.isFirst);
    await FirebaseAuth.instance.signOut();
  }

  // ---------- layout ----------

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text("Settings")),
      body: ListenableBuilder(
        listenable: Listenable.merge([ThemeController.color, ThemeController.mode, ThemeController.glass]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          // each block rises in after the one above it
          children: [
            _ProfileCard(
              name: _shownName(user),
              email: user?.email ?? '',
              onTap: _openAccount,
            ),
            _Section(
              title: "This phone",
              tiles: [
                _Tile(
                  icon: Icons.phone_android,
                  title: "Device name",
                  subtitle: _deviceName ?? "Reading...",
                  trailing: Icon(Icons.edit_outlined, size: 20, color: p.muted),
                  onTap: _deviceName == null ? null : _renameDevice,
                ),
              ],
              footer: "This is the name your laptop shows when this phone connects.",
            ),
            _Section(
              title: "Appearance",
              footer: "Tap the sun or moon to switch, then pick a colour. "
                  "Colours are soft and pale in light mode and deep and dark in dark mode.",
              child: const _Appearance(),
            ),
            _Section(
              title: "Storage",
              tiles: [
                _Tile(
                  icon: Icons.cleaning_services_outlined,
                  title: "Clear cache",
                  subtitle: _cacheBytes == null ? "Working..." : sizeText(_cacheBytes!),
                  onTap: _cacheBytes == null || _cacheBytes == 0 ? null : _clearCache,
                ),
              ],
              footer: "Temporary files left over from downloads, uploads and previews.",
            ),
            _Section(
              title: "Session",
              tiles: [
                _Tile(
                  icon: Icons.logout,
                  color: p.bad,
                  title: "Log out",
                  subtitle: user?.email ?? '',
                  onTap: _logOut,
                ),
              ],
            ),
          ].animate(interval: 70.ms).fadeIn(duration: 300.ms).slideY(
                begin: 0.05,
                end: 0,
                curve: Curves.easeOut,
              ),
        ),
      ),
    );
  }
}

// ---------- building blocks ----------

String _initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  final first = words.first[0];
  final second = words.length > 1 ? words.last[0] : '';
  return (first + second).toUpperCase();
}

/// Who is signed in, with a way into the account screen
class _ProfileCard extends StatelessWidget {
  final String name;
  final String email;
  final VoidCallback onTap;
  const _ProfileCard({required this.name, required this.email, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: GlassCard(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.accent.withValues(alpha: 0.14),
                  ),
                  child: Text(
                    _initials(name),
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: p.accent),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.muted),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Name, date of birth and password",
                        style: TextStyle(fontSize: 12, color: p.accent),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: p.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small heading, then either a group of rows or any widget, then an optional note
class _Section extends StatelessWidget {
  final String title;
  final List<Widget>? tiles;
  final Widget? child;
  final String? footer;
  const _Section({required this.title, this.tiles, this.child, this.footer});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: p.muted,
              ),
            ),
          ),
          if (tiles != null)
            GlassCard(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < tiles!.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 64, color: p.line),
                    tiles![i],
                  ],
                ],
              ),
            ),
          if (child != null) child!,
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 8),
              child: Text(footer!, style: TextStyle(fontSize: 12, color: p.muted)),
            ),
        ],
      ),
    );
  }
}

/// One row: a tinted icon, a title and a line under it
class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color; // tints the icon and title (used for log out)
  final Widget? trailing;
  final VoidCallback? onTap;
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tint = color ?? p.accent;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 20, color: tint),
      ),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: subtitle == null || subtitle!.isEmpty
          ? null
          : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
    );
  }
}

/// Sun / moon switch on top, colour previews underneath
class _Appearance extends StatelessWidget {
  const _Appearance();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dark = p.brightness == Brightness.dark;
    final choice = ThemeController.color.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassCard(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dark ? "Dark mode" : "Light mode",
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dark ? "Easy on the eyes at night" : "Bright and clear by day",
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ],
                  ),
                ),
                _SunMoonSwitch(dark: dark),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          margin: EdgeInsets.zero,
          child: SwitchListTile(
            title: const Text("Frosted glass", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: Text("See-through cards that blur the colour behind them",
                style: TextStyle(fontSize: 12, color: p.muted)),
            value: ThemeController.glass.value,
            onChanged: ThemeController.setGlass,
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            "COLOUR",
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: p.muted,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 10.0;
            final width = (box.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final name in themeColors)
                  _ThemeTile(
                    name: name,
                    // each swatch is shown in the current mode: pale when light, dark when dark
                    palette: paletteFor(name, p.brightness),
                    selected: name == choice,
                    width: width,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// A pill with a sun on the left and a moon on the right; the knob slides between them
class _SunMoonSwitch extends StatelessWidget {
  final bool dark;
  const _SunMoonSwitch({required this.dark});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      toggled: dark,
      label: dark ? "Dark mode, switch to light" : "Light mode, switch to dark",
      child: GestureDetector(
        onTap: () => ThemeController.setDark(!dark),
        child: Container(
          width: 88,
          height: 44,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.line),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Icon(Icons.light_mode_outlined, size: 18, color: p.muted),
                  Icon(Icons.dark_mode_outlined, size: 18, color: p.muted),
                ],
              ),
              AnimatedAlign(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, anim) => RotationTransition(
                      turns: Tween(begin: 0.85, end: 1.0).animate(anim),
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Icon(
                      dark ? Icons.dark_mode : Icons.light_mode,
                      key: ValueKey(dark),
                      size: 20,
                      color: p.background,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One colour preview, painted in the colours it will give the app
class _ThemeTile extends StatelessWidget {
  final String name;
  final AppPalette palette;
  final bool selected;
  final double width;
  const _ThemeTile({
    required this.name,
    required this.palette,
    required this.selected,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final title = "${name[0].toUpperCase()}${name.substring(1)}";

    return Semantics(
      button: true,
      selected: selected,
      label: "$title colour",
      child: GestureDetector(
        onTap: () => ThemeController.selectColor(name),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: width,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? p.accent : p.line,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (final c in [p.accent, p.good, p.warn])
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                  const Spacer(),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: selected ? 1 : 0,
                    child: Icon(Icons.check_circle, size: 16, color: p.accent),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // a tiny card with a stand-in usage bar
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: p.panel,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: p.line),
                ),
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: p.line,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: 0.6,
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.accent,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
