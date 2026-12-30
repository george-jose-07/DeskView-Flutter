import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'file_entry.dart';
import 'thumbnail_cache.dart';

enum FileView {
  list('List', Icons.view_list),
  compact('Compact list', Icons.view_headline),
  grid('Grid', Icons.grid_view);

  final String label;
  final IconData icon;
  const FileView(this.label, this.icon);
}

String sizeText(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

IconData iconFor(FileKind kind) => switch (kind) {
      FileKind.folder => Icons.folder,
      FileKind.image => Icons.image_outlined,
      FileKind.video => Icons.movie_outlined,
      FileKind.audio => Icons.audiotrack_outlined,
      FileKind.document => Icons.description_outlined,
      FileKind.other => Icons.insert_drive_file_outlined,
    };

class FileRow extends StatelessWidget {
  final FileEntry entry;
  final bool compact;
  final VoidCallback? onTap;
  const FileRow({super.key, required this.entry, required this.compact, this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
        dense: compact,
        visualDensity: compact ? VisualDensity.compact : null,
        leading: Icon(iconFor(entry.kind), size: compact ? 20 : 24),
        title: Text(entry.name, maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis),
        subtitle: compact || entry.isDir ? null : Text(sizeText(entry.size)),
        trailing: compact && !entry.isDir ? Text(sizeText(entry.size)) : null,
        onTap: onTap,
      );
}

class FileTile extends StatelessWidget {
  final FileEntry entry;
  final String path; // full path on the laptop
  final ThumbnailCache? thumbnails; // null = previews off
  final VoidCallback? onTap;
  const FileTile({
    super.key,
    required this.entry,
    required this.path,
    required this.thumbnails,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = Center(child: Icon(iconFor(entry.kind), size: 40));
    final cache = thumbnails;
    final preview = cache != null &&
        entry.canPreview &&
        entry.size <= ThumbnailCache.maxBytes;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: p.panel,
                child: preview
                    ? _Thumbnail(
                        key: ValueKey('${cache.generation}:$path'),
                        cache: cache,
                        path: path,
                        fallback: icon,
                      )
                    : icon,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatefulWidget {
  final ThumbnailCache cache;
  final String path;
  final Widget fallback;
  const _Thumbnail({
    super.key,
    required this.cache,
    required this.path,
    required this.fallback,
  });

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _file = widget.cache.cached(widget.path);
    if (_file == null) _load();
  }

  Future<void> _load() async {
    final file = await widget.cache.load(widget.path, () => mounted);
    if (mounted && file != null) setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return widget.fallback;
    return Image.file(
      file,
      fit: BoxFit.cover,
      cacheWidth: 300, // decode small to save memory
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}
