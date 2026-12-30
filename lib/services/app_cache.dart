import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The app's cache folder: opened downloads, copies of files picked for upload
/// and image previews. Files you saved to the phone are stored elsewhere.
class AppCache {
  /// Total size in bytes
  static Future<int> size() async {
    var total = 0;
    try {
      final dir = await getTemporaryDirectory();
      await for (final item in dir.list(recursive: true, followLinks: false)) {
        if (item is File) total += await item.length();
      }
    } on FileSystemException {
      // a file disappeared while counting: report what was counted
    }
    return total;
  }

  /// Deletes everything inside the cache folder, but keeps the folder itself
  static Future<void> clear() async {
    final dir = await getTemporaryDirectory();
    await for (final item in dir.list(followLinks: false)) {
      try {
        await item.delete(recursive: true);
      } on FileSystemException {
        // in use or already gone: skip it, the new size will show what is left
      }
    }
  }
}
