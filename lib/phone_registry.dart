import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone_name.dart';

const _installKey = 'install_id';

/// A random id made once per install of the app (the phone's counterpart of the
/// laptop's device_id.txt). It is not a hardware id, so it changes if the app is
/// uninstalled and installed again.
Future<String> _installId(SharedPreferences prefs) async {
  final saved = prefs.getString(_installKey);
  if (saved != null && saved.isNotEmpty) return saved;
  final random = Random.secure();
  final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  await prefs.setString(_installKey, id);
  return id;
}

/// What the phone itself reports about its hardware and system.
Future<Map<String, dynamic>> _phoneDetails() async {
  final plugin = DeviceInfoPlugin();
  try {
    if (Platform.isAndroid) {
      final i = await plugin.androidInfo;
      return {
        'platform': 'android',
        'os': 'Android ${i.version.release}',
        'sdk_int': i.version.sdkInt,
        'manufacturer': i.manufacturer,
        'brand': i.brand,
        'model': i.model,
        'is_physical_device': i.isPhysicalDevice,
      };
    }
    if (Platform.isIOS) {
      final i = await plugin.iosInfo;
      return {
        'platform': 'ios',
        'os': '${i.systemName} ${i.systemVersion}',
        'manufacturer': 'Apple',
        'model': i.utsname.machine,
        'is_physical_device': i.isPhysicalDevice,
      };
    }
  } catch (e) {
    debugPrint('Could not read the phone details: $e');
  }
  return {'platform': Platform.operatingSystem};
}

/// Saves this phone to Firebase in the "phones" collection, the same way the
/// laptop app saves the laptop to "devices" (register_device in webrtc_server.py):
///
///   name          the phone's own name (like the laptop's host name)
///   display_name  the name you chose in the app; empty means "use name"
///   os            the system version (like the laptop's "os")
///   owner_uid     the signed-in account
///   owner_email
///   created_at    set only the first time this phone is saved
///   last_seen     updated every time
///
/// Called whenever someone is signed in: right after a login, and each time the
/// app starts with a saved login. The record id is "<uid>_<install id>", so a
/// second account on the same phone gets its own record and never touches the
/// first account's. Failing to save never blocks the app.
Future<void> registerThisPhone([User? signedIn]) async {
  final user = signedIn ?? FirebaseAuth.instance.currentUser;
  if (user == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final install = await _installId(prefs);
    final savedKey = 'phone_registered_${user.uid}';
    final first = !(prefs.getBool(savedKey) ?? false);

    await FirebaseFirestore.instance.collection('phones').doc('${user.uid}_$install').set({
      'name': await phoneModelName(),
      'display_name': await loadCustomPhoneName(),
      ...await _phoneDetails(),
      'owner_uid': user.uid,
      'owner_email': user.email,
      'last_seen': FieldValue.serverTimestamp(),
      if (first) 'created_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (first) await prefs.setBool(savedKey, true);
  } catch (e) {
    debugPrint('Could not save this phone to Firebase: $e');
  }
}
