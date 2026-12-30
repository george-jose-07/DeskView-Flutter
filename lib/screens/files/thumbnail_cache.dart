import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'files_channel.dart';

/// Image previews. The laptop has no thumbnail request, so each preview is the
/// whole image, downloaded once while this screen is open.
class ThumbnailCache {
  static const maxBytes = 5 * 1024 * 1024; // larger images show an icon

  final FilesChannel channel;
  ThumbnailCache(this.channel);

  final Map<String, File> _files = {};
  final Set<String> _failed = {};
  final Map<String, Future<File?>> _loading = {};
  final Map<String, List<bool Function()>> _waiting = {};
  Future<Directory>? _dir;
  int _count = 0;
  int generation = 0; // changes on clear(), so previews reload

  File? cached(String path) => _files[path];

  /// [wanted] lets a preview that scrolled off screen be skipped.
  Future<File?> load(String path, bool Function() wanted) {
    final ready = _files[path];
    if (ready != null || _failed.contains(path)) return Future.value(ready);
    (_waiting[path] ??= []).add(wanted);
    return _loading[path] ??= _fetch(path).whenComplete(() {
      _loading.remove(path);
      _waiting.remove(path);
    });
  }

  Future<File?> _fetch(String path) async {
    final started = generation;
    try {
      final dir = await (_dir ??= getTemporaryDirectory()
          .then((t) => t.createTemp('thumbs')));
      final file = File('${dir.path}/${_count++}');
      final error = await channel.download(
        path,
        file,
        background: true,
        stillWanted: () => _waiting[path]?.any((w) => w()) ?? false,
      );
      if (started != generation) return null;
      if (error == null) return _files[path] = file;
      if (error != cancelledTransfer) _failed.add(path);
    } catch (_) {
      _failed.add(path);
    }
    return null;
  }

  void clear() {
    generation++;
    _files.clear();
    _failed.clear();
  }

  Future<void> dispose() async {
    clear();
    try {
      await (await _dir)?.delete(recursive: true);
    } catch (_) {}
  }
}
