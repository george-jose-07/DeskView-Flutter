import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'dashboard_screen.dart';
import 'app_theme.dart';
import 'phone_name.dart';
import 'rtc_service.dart';
import 'settings_screen.dart';
import 'ui.dart' show Skeleton;

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  Future<String?> _askName(
      BuildContext context, {
        required String title,
        required String initial,
        required String hint,
      }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text("Save"),
          ),
        ],
      ),
    );
  }

  Future<void> _renamePhone(BuildContext context) async {
    final current = await loadPhoneName();
    if (!context.mounted) return;
    final name = await _askName(
      context,
      title: "Name of this phone",
      initial: current,
      hint: "e.g. George's phone",
    );
    if (name == null) return;
    await savePhoneName(name);
    final shown = await loadPhoneName();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        "Your laptop will show this phone as \"$shown\" the next time you connect.",
      ),
    ));
  }

  Future<void> _renameDevice(
      BuildContext context,
      DocumentReference<Map<String, dynamic>> ref,
      String current,
      ) async {
    final name = await _askName(
      context,
      title: "Name this laptop",
      initial: current,
      hint: "e.g. Home laptop",
    );
    if (name == null) return;
    try {
      await ref.update({"display_name": name});
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Could not rename: $e")),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Your devices"),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: "Settings",
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.phone_android),
            tooltip: "Name of this phone",
            onPressed: () => _renamePhone(context),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: "Log out",
            onPressed: () async {
              await RtcService.instance.disconnect();
              await FirebaseAuth.instance.signOut();
            },
          ),
        ],
      ),
      body: user == null
          ? const _DeviceSkeletons()
          : Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              // A live list: costs a read only when a device changes
              stream: FirebaseFirestore.instance
                  .collection("devices")
                  .where("owner_uid", isEqualTo: user.uid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text("Could not load your devices:\n${snapshot.error}"),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const _DeviceSkeletons();
                }
                final docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        "No devices yet.\n\nSign in with this same account in the "
                            "DeskView app on your laptop and it will appear here.",
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ).animate().fadeIn(duration: 400.ms);
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final d = doc.data();
                    final hostname = (d["name"] ?? "").toString();
                    final custom = (d["display_name"] ?? "").toString().trim();
                    final name = custom.isNotEmpty
                        ? custom
                        : (hostname.isNotEmpty ? hostname : "Unknown");
                    final access = d["access_granted"] == true;
                    final online = d["online"] == true;
                    final gpu = (d["gpu_name"] ?? "").toString();
                    final ram = d["ram_total_gb"];
                    final extra = <String>[
                      if (custom.isNotEmpty && hostname.isNotEmpty) hostname,
                      if (gpu.isNotEmpty) gpu,
                      if (ram != null) "$ram GB RAM",
                    ];

                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      leading: Icon(
                        Icons.laptop,
                        color: access && online ? context.palette.good : context.palette.muted,
                      ),
                      title: Text(name),
                      subtitle: Text(
                        "${access ? "Access on" : "Access off"} · "
                            "${online ? "Online" : "Offline"}"
                            "${extra.isEmpty ? "" : "\n${extra.join(" · ")}"}",
                      ),
                      isThreeLine: extra.isNotEmpty,
                      trailing: const Icon(Icons.chevron_right),
                      onLongPress: () => _renameDevice(context, doc.reference, name),
                      onTap: () {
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
                            builder: (_) => DashboardScreen(
                              deviceId: doc.id,
                              deviceName: name,
                            ),
                          ),
                        );
                      },
                    ),
                    )
                        // Cards rise in one after another the first time the list
                        // appears. Live updates keep the same widgets, so no replay.
                        .animate()
                        .fadeIn(duration: 300.ms, delay: (60 * (i < 8 ? i : 8)).ms)
                        .slideY(begin: 0.08, end: 0, curve: Curves.easeOut);
                  },
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              "Long-press a laptop to rename it.",
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shimmering device cards shown while the list loads
class _DeviceSkeletons extends StatelessWidget {
  const _DeviceSkeletons();

  @override
  Widget build(BuildContext context) => Semantics(
    label: "Loading your devices",
    child: ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => const Card(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Skeleton(width: 24, height: 24, radius: 6),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 140, height: 15),
                    SizedBox(height: 10),
                    Skeleton(width: 190, height: 11),
                    SizedBox(height: 8),
                    Skeleton(width: 150, height: 11),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
