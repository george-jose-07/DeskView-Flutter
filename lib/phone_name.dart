import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'phone_name';

/// The name this phone shows to your laptop: the one you chose, or the phone's model.
Future<String> loadPhoneName() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(_key);
  if (saved != null && saved.trim().isNotEmpty) return saved.trim();
  try {
    final info = await DeviceInfoPlugin().androidInfo;
    var maker = info.manufacturer;
    if (maker.isNotEmpty) maker = maker[0].toUpperCase() + maker.substring(1);
    final model = info.model;
    final text = model.toLowerCase().startsWith(maker.toLowerCase()) ? model : '$maker $model';
    final trimmed = text.trim();
    return trimmed.isEmpty ? 'My phone' : trimmed;
  } catch (_) {
    return 'My phone';
  }
}

Future<void> savePhoneName(String name) async {
  final prefs = await SharedPreferences.getInstance();
  final clean = name.trim();
  if (clean.isEmpty) {
    await prefs.remove(_key); // an empty name goes back to the phone's model
  } else {
    await prefs.setString(_key, clean);
  }
}