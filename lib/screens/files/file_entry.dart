/// One item in a shared folder, plus the sort and filter rules.
/// Plain Dart (no Flutter), so it is easy to test.
class FileEntry {
  final String name;
  final bool isDir;
  final int size;

  const FileEntry({required this.name, required this.isDir, this.size = 0});

  factory FileEntry.fromMap(Map<dynamic, dynamic> m) => FileEntry(
        name: (m['name'] ?? '').toString(),
        isDir: m['dir'] == true,
        size: (m['size'] as num?)?.toInt() ?? 0,
      );

  String get extension {
    final dot = name.lastIndexOf('.');
    return isDir || dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  FileKind get kind {
    if (isDir) return FileKind.folder;
    final ext = extension;
    for (final e in _extensions.entries) {
      if (e.value.contains(ext)) return e.key;
    }
    return FileKind.other;
  }

  /// Formats Flutter can draw by itself (not HEIC or SVG)
  bool get canPreview =>
      const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(extension);
}

enum FileKind { folder, image, video, audio, document, other }

const _extensions = <FileKind, Set<String>>{
  FileKind.image: {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'svg'},
  FileKind.video: {'mp4', 'mkv', 'mov', 'avi', 'webm', 'm4v'},
  FileKind.audio: {'mp3', 'wav', 'm4a', 'flac', 'aac', 'ogg'},
  FileKind.document: {
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'md', 'csv', 'rtf', 'odt',
  },
};

enum SortBy {
  name('Name'),
  size('Size'),
  type('Type');

  final String label;
  const SortBy(this.label);
}

enum FileFilter {
  all('All', null),
  images('Images', FileKind.image),
  videos('Videos', FileKind.video),
  audio('Audio', FileKind.audio),
  documents('Documents', FileKind.document),
  other('Other', FileKind.other);

  final String label;
  final FileKind? kind;
  const FileFilter(this.label, this.kind);
}

/// Folders always stay (so you can keep browsing) and are always listed first.
List<FileEntry> arrange(
  List<FileEntry> entries, {
  required SortBy sortBy,
  required bool ascending,
  required FileFilter filter,
}) {
  int byName(FileEntry a, FileEntry b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  final shown = entries
      .where((e) => e.isDir || filter.kind == null || e.kind == filter.kind)
      .toList();

  shown.sort((a, b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    var order = switch (sortBy) {
      SortBy.name => byName(a, b),
      SortBy.size => a.size.compareTo(b.size),
      SortBy.type => a.extension.compareTo(b.extension),
    };
    if (order == 0) order = byName(a, b);
    return ascending ? order : -order;
  });
  return shown;
}
