import '../../widgets/glass.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../widgets/motion.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/theme/app_theme.dart';
import '../dashboard/dashboard_screen.dart';
import '../../widgets/logo.dart';
import '../settings/settings_screen.dart';
import '../../widgets/ui.dart' show Skeleton, reduceMotion;

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// The name shown for a laptop: the one you gave it, else its own name
String _nameOf(Map<String, dynamic> d) {
  final custom = (d["display_name"] ?? "").toString().trim();
  if (custom.isNotEmpty) return custom;
  final host = (d["name"] ?? "").toString();
  return host.isNotEmpty ? host : "Unknown";
}

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final _hidden = <String>{}; // deleted, but still inside the undo window
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  Query<Map<String, dynamic>> _query(String uid) =>
      FirebaseFirestore.instance.collection("devices").where("owner_uid", isEqualTo: uid);

  Future<void>? _checking; // one check at a time

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) _checkOnline(uid);
  }

  Future<void> _checkOnline(String uid) =>
      _checking ??= _pingLaptops(uid).whenComplete(() => _checking = null);

  /// Asks every laptop to answer, and marks the silent ones offline
  Future<void> _pingLaptops(String uid) async {
    const server = GetOptions(source: Source.server);
    const wait = Duration(seconds: 5);
    try {
      final docs = (await _query(uid).get(server)).docs;
      final ping = DateTime.now().millisecondsSinceEpoch;
      await Future.wait(docs.map((d) => d.reference.update({'ping': ping}))).timeout(wait);
      await Future.delayed(wait);
      for (final d in (await _query(uid).get(server)).docs) {
        final data = d.data();
        // a different ping means another phone is checking: leave it to that one
        if (data['online'] == true && data['ping'] == ping && data['pong'] != ping) {
          await d.reference.update({'online': false});
        }
      }
    } catch (e) {
      debugPrint('Online check failed: $e');
    }
  }

  Future<void> _refresh(String uid) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _query(uid).get(const GetOptions(source: Source.server));
      await _checkOnline(uid);
      if (mounted) setState(() => _stream = _query(uid).snapshots());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Could not refresh: $e")));
    }
  }

  void _undoBar(ScaffoldMessengerState messenger, String text, VoidCallback onUndo,
      [VoidCallback? onExpire]) {
    messenger.hideCurrentSnackBar();
    var open = true;
    Timer? timer;
    final bar = messenger.showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 5),
      action: SnackBarAction(
        label: "Undo",
        onPressed: () {
          timer?.cancel();
          onUndo();
        },
      ),
    ));
    bar.closed.then((_) => open = false);
    // our own timer: newer Flutter keeps snackbars with actions on screen
    timer = Timer(const Duration(seconds: 5), () {
      if (open) bar.close();
      onExpire?.call();
    });
  }

  Future<void> _rename(_Doc doc, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final old = (doc.data()["display_name"] ?? "").toString();
    var text = name;
    final next = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text("Edit name"),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(helperText: "Leave empty to use the laptop's own name"),
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text("Cancel")),
          FilledButton(onPressed: () => Navigator.pop(c, text.trim()), child: const Text("Save")),
        ],
      ),
    );
    if (next == null || next == name) return;
    Future<void> save(String value) async {
      try {
        await doc.reference.update({"display_name": value});
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text("Could not rename: $e")));
      }
    }

    // not awaited: an offline write only completes once the server has it
    save(next);
    _undoBar(messenger, "Name updated", () => save(old));
  }

  void _open(BuildContext context, _Doc doc, String name, bool access) {
    if (!access) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Remote access is off for this laptop. "
                "Turn it on from the DeskView app on the laptop.",
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(deviceId: doc.id, deviceName: name),
      ),
    );
  }

  Future<void> _delete(BuildContext context, _Doc doc, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("Delete $name?"),
        content: const Text(
          "This removes the laptop and its connection data from your account. "
              "It comes back, with access off, if DeskView is opened there while still signed in.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text("Cancel")),
          HoldButton(label: "Hold to delete", onDone: () => Navigator.pop(c, true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _hidden.add(doc.id));
    void restore() {
      if (mounted) setState(() => _hidden.remove(doc.id));
    }

    // nothing is removed from Firebase until the undo window closes
    _undoBar(messenger, "$name deleted", restore, () async {
      await _remove(messenger, doc);
      restore();
    });
  }

  Future<void> _remove(ScaffoldMessengerState messenger, _Doc doc) async {
    final call = FirebaseFirestore.instance.collection("calls").doc(doc.id);
    try {
      // connection data first, while the device record still shows who owns it
      try {
        for (final d in (await call.collection("callerCandidates").get()).docs) {
          await d.reference.delete();
        }
        await call.delete();
      } catch (e) {
        debugPrint("Could not delete the connection data: $e");
      }
      await doc.reference.delete();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Could not delete: $e")));
    }
  }

  Widget _card(BuildContext context, _Doc doc, int i) {
    final d = doc.data();
    final name = _nameOf(d);
    final access = d["access_granted"] == true;
    final online = d["online"] == true;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      // Cards rise in one after another the first time the list appears. Live
      // updates keep the same widgets, so they don't replay.
      key: ValueKey(doc.id),
      child: _DeviceCard(
        name: name,
        online: online,
        access: access,
        onTap: () => _open(context, doc, name, access),
        onMenu: (choice) {
          if (choice == "edit") _rename(doc, name);
          if (choice == "delete") _delete(context, doc, name);
        },
      )
          .animate()
          .fadeIn(duration: 300.ms, delay: (60 * (i < 8 ? i : 8)).ms)
          .slideY(begin: 0.08, end: 0, curve: Curves.easeOut),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            DeskViewLogo(size: 32),
            SizedBox(width: 12),
            Text("Your devices"),
          ],
        ),
        actions: [
          SpinIconButton(
            icon: Icons.tune,
            tooltip: "Settings",
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: user == null
          ? const _DeviceSkeletons()
          : RefreshIndicator.noSpinner(
        onRefresh: () => _refresh(user.uid),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          // A live list: costs a read only when a device changes
          stream: _stream ??= _query(user.uid).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _ErrorState(error: "${snapshot.error}");
            }
            if (!snapshot.hasData) return const _DeviceSkeletons();

            // laptops that are online come first, then by name
            final docs = snapshot.data!.docs.where((d) => !_hidden.contains(d.id)).toList()..sort((a, b) {
              final ao = a.data()["online"] == true ? 0 : 1;
              final bo = b.data()["online"] == true ? 0 : 1;
              if (ao != bo) return ao - bo;
              return _nameOf(a.data()).toLowerCase().compareTo(_nameOf(b.data()).toLowerCase());
            });
            if (docs.isEmpty) return const _EmptyState();

            final online = docs.where((d) => d.data()["online"] == true).length;
            final first = (user.displayName ?? "").trim().split(" ").first;

            return ListView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _Header(first: first, total: docs.length, online: online),
                for (final (i, doc) in docs.indexed) _card(context, doc, i),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------- header and hint ----------

class _Header extends StatelessWidget {
  final String first;
  final int total;
  final int online;
  const _Header({required this.first, required this.total, required this.online});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            first.isEmpty ? "Welcome back" : "Hi, $first",
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          CountUp(
            online.toDouble(),
                (v) => "$total ${total == 1 ? "laptop" : "laptops"} · ${v.round()} online",
            style: TextStyle(fontSize: 14, color: p.muted),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 350.ms);
  }
}

// ---------- one laptop ----------

class _DeviceCard extends StatelessWidget {
  final String name;
  final bool online;
  final bool access;
  final VoidCallback onTap;
  final ValueChanged<String> onMenu;

  const _DeviceCard({
    required this.name,
    required this.online,
    required this.access,
    required this.onTap,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ready = online && access;

    return PressScale(
        child: Semantics(
          button: true,
          label: "$name, ${online ? "online" : "offline"}, "
              "remote access ${access ? "on" : "off"}",
          child: GlassCard(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Opacity(
              // a laptop you can't use right now sits back a little
              opacity: ready ? 1 : 0.8,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      _DeviceIcon(online: online, ready: ready),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _Pill(
                                  text: online ? "Online" : "Offline",
                                  color: online ? p.good : p.muted,
                                ),
                                _Pill(
                                  text: access ? "Access on" : "Access off",
                                  color: access ? p.accent : p.warn,
                                  icon: access ? Icons.lock_open : Icons.lock_outline,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: "Device options",
                        icon: Icon(Icons.more_vert, color: p.muted),
                        position: PopupMenuPosition.under,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        clipBehavior: Clip.antiAlias,
                        onSelected: onMenu,
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: "edit", child: ListTile(leading: Icon(Icons.edit_outlined), title: Text("Edit name"))),
                          PopupMenuItem(value: "delete", child: ListTile(leading: Icon(Icons.delete_outline), title: Text("Delete device"))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
  }
}

/// A laptop badge with a status dot; the dot of an online laptop gently pulses
class _DeviceIcon extends StatelessWidget {
  final bool online;
  final bool ready;
  const _DeviceIcon({required this.online, required this.ready});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tint = ready ? p.accent : p.muted;
    final dotColor = online ? p.good : p.muted;

    Widget dot = Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: dotColor,
        shape: BoxShape.circle,
        border: Border.all(color: p.panel, width: 2),
      ),
    );

    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.laptop_mac, color: tint),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (online && !reduceMotion(context))
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: p.good.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                    ),
                  )
                      .animate(onPlay: (c) => c.repeat())
                      .scaleXY(begin: 1, end: 2.4, duration: 1800.ms, curve: Curves.easeOut)
                      .fadeOut(duration: 1800.ms),
                dot,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const _Pill({required this.text, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 12, color: color)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}

// ---------- empty, error and loading ----------

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const steps = [
      "Install DeskView on your laptop",
      "Sign in there with this same account",
      "Your laptop shows up here by itself",
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.accent.withValues(alpha: 0.12),
                ),
                child: Icon(Icons.laptop_mac, size: 40, color: p.accent),
              ),
              const SizedBox(height: 22),
              const Text(
                "No laptops yet",
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                "Add your first one in three steps.",
                style: TextStyle(fontSize: 14, color: p.muted),
              ),
              const SizedBox(height: 24),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: p.accent),
                        ),
                        child: Text(
                          "${i + 1}",
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Text(steps[i], style: const TextStyle(fontSize: 14))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.04, end: 0, curve: Curves.easeOut);
  }
}

class _ErrorState extends StatelessWidget {
  final String error;
  const _ErrorState({required this.error});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, size: 44, color: p.bad),
            const SizedBox(height: 16),
            const Text(
              "Couldn't load your devices",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              "Check your internet connection. The list updates by itself once you're back online.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
            const SizedBox(height: 12),
            Text(
              error,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shimmering cards in the shape of the real ones, shown while the list loads
class _DeviceSkeletons extends StatelessWidget {
  const _DeviceSkeletons();

  @override
  Widget build(BuildContext context) => Semantics(
    label: "Loading your devices",
    child: ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) => i == 0
          ? const Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(width: 140, height: 24, radius: 6),
            SizedBox(height: 10),
            Skeleton(width: 110, height: 13),
            SizedBox(height: 16),
            _SkeletonCard(),
          ],
        ),
      )
          : const _SkeletonCard(),
    ),
  );
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) => const GlassCard(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: EdgeInsets.all(16),
      child: Row(
        children: [
          Skeleton(width: 48, height: 48, radius: 12),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(width: 130, height: 15),
                SizedBox(height: 12),
                Row(
                  children: [
                    Skeleton(width: 62, height: 22, radius: 11),
                    SizedBox(width: 6),
                    Skeleton(width: 82, height: 22, radius: 11),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}