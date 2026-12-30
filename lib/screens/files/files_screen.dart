import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dashboard/connecting_screen.dart' show describeError;
import '../../widgets/desk_loader.dart';
import '../../services/link_watch.dart';
import 'file_entry.dart';
import 'file_views.dart';
import 'files_channel.dart';
import 'thumbnail_cache.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  final _watch = LinkWatch(); // true when the connection to the laptop has dropped
  bool _wasLost = false;
  final _files = FilesChannel();
  late final _thumbnails = ThumbnailCache(_files);
  String _path = "/";
  List<FileEntry> _entries = [];
  bool _truncated = false;
  bool _loading = true;
  bool _loaded = false; // true once a folder has been listed: later loads are short
  String _error = "";

  // How the folder is shown. Everything except the filter is remembered.
  FileView _view = FileView.list;
  SortBy _sortBy = SortBy.name;
  bool _ascending = true;
  bool _previews = true;
  FileFilter _filter = FileFilter.all;

  // One download, or one batch of uploads, at a time
  bool _transferring = false;
  bool _cancelled = false; // Cancel was tapped: stop the whole batch
  bool _skipped = false; // Skip was tapped: stop only this file
  bool _picking = false;
  int _batchSize = 1;
  String _progress = "";
  double? _progressValue;
  int _lastProgressMs = 0;

  @override
  void initState() {
    super.initState();
    _watch.addListener(_onLinkChange);
    _loadPrefs();
    _open();
  }

  @override
  void dispose() {
    _watch.dispose();
    _cancelled = true;
    _files.close();
    _thumbnails.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _view = FileView.values.asNameMap()[prefs.getString("files_view")] ?? _view;
      _sortBy = SortBy.values.asNameMap()[prefs.getString("files_sort")] ?? _sortBy;
      _ascending = prefs.getBool("files_ascending") ?? _ascending;
      _previews = prefs.getBool("files_previews") ?? _previews;
    });
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString("files_view", _view.name);
    await prefs.setString("files_sort", _sortBy.name);
    await prefs.setBool("files_ascending", _ascending);
    await prefs.setBool("files_previews", _previews);
  }

  // ---------- connection ----------

  // A dropped connection ends any transfer; after a reconnect the folder is
  // opened again on a new channel, in the same place as before.
  void _onLinkChange() {
    if (!mounted) return;
    if (_watch.value) {
      _wasLost = true;
      _cancelled = true; // the rest of an upload batch is dropped too
      _files.fail("The connection was lost");
    } else if (_wasLost) {
      _wasLost = false;
      _thumbnails.clear(); // retry previews that failed when the link dropped
      setState(() {
        _loading = true;
        _error = "";
      });
      _open(path: _path);
    }
  }

  Future<void> _open({String path = "/"}) async {
    try {
      await _files.open();
      await _load(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  // ---------- browsing ----------

  Future<void> _load(String path) async {
    setState(() {
      _loading = true;
      _error = "";
    });
    try {
      final reply = await _files.request({"op": "list", "path": path});
      if (reply["op"] == "error") throw Exception(reply["message"]);
      final list = (reply["entries"] as List)
          .map((e) => FileEntry.fromMap(e as Map))
          .toList();
      if (!mounted) return;
      setState(() {
        if (path != _path) _filter = FileFilter.all;
        _path = path;
        _entries = list;
        _truncated = reply["truncated"] == true;
        _loading = false;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  String _join(String base, String name) =>
      base == "/" ? "/$name" : "$base/$name";

  String _parent(String p) {
    final i = p.lastIndexOf("/");
    return i <= 0 ? "/" : p.substring(0, i);
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _updateProgress(String verb, int done, int total) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastProgressMs < 250 || !mounted) return;
    _lastProgressMs = now;
    setState(() {
      _progressValue = total > 0 ? done / total : null;
      _progress = total > 0
          ? "$verb ${sizeText(done)} of ${sizeText(total)}"
          : "$verb ${sizeText(done)}";
    });
  }

  void _startTransfer(String text, {int files = 1}) {
    setState(() {
      _transferring = true;
      _cancelled = false;
      _skipped = false;
      _batchSize = files;
      _progress = text;
      _progressValue = null;
    });
  }

  void _endTransfer() {
    if (!mounted) return;
    setState(() {
      _transferring = false;
      _progress = "";
      _progressValue = null;
    });
  }

  void _cancel() {
    _cancelled = true;
    _files.cancel();
    setState(() => _progress = "Cancelling...");
  }

  void _skip() {
    _skipped = true;
    _files.cancel();
  }

  Future<void> _download(String name, {required bool save}) async {
    if (_transferring) return;
    _startTransfer("Downloading $name...");
    final dir = await getTemporaryDirectory();
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), "_");
    final file = File("${dir.path}${Platform.pathSeparator}$safe");

    final error = await _files.download(
      _join(_path, name),
      file,
      onProgress: (done, total) => _updateProgress("Downloading", done, total),
      stillWanted: () => !_cancelled,
    );
    _endTransfer();

    if (error != null) {
      _toast(error == cancelledTransfer ? "Download cancelled" : error);
      return;
    }
    if (save) {
      await _saveToPhone(file, name);
    } else {
      _toast("Downloaded $name");
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) _toast(result.message);
    }
  }

  /// Saves a downloaded file where you choose on the phone (for example Downloads).
  Future<void> _saveToPhone(File file, String name) async {
    try {
      final size = await file.length();
      if (size > 300 * 1024 * 1024) {
        _toast("That file is over 300 MB, which is too large to save this way. Opening it instead.");
        final result = await OpenFilex.open(file.path);
        if (result.type != ResultType.done) _toast(result.message);
        return; // the copy stays in the app's cache so the viewer can read it
      }
      final bytes = await file.readAsBytes();
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: "Save to phone",
        fileName: name,
        bytes: bytes,
      );
      _toast(saved == null ? "Not saved" : "Saved $name");
    } catch (e) {
      _toast("Could not save: $e");
    }
    try {
      if (await file.exists()) await file.delete(); // the cached copy is no longer needed
    } catch (_) {}
  }
  // ---------- upload ----------

  Future<void> _upload() async {
    if (_transferring || _picking) return;
    if (_path == "/") {
      _toast("Open a shared folder first, then upload into it.");
      return;
    }
    final folder = _path;
    _picking = true;
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(allowMultiple: true);
    } finally {
      _picking = false;
    }
    final picked = result?.files.where((f) => f.path != null).toList() ?? [];
    if (picked.isEmpty || !mounted || _transferring) return;

    _startTransfer("Uploading...", files: picked.length);
    var uploaded = 0;
    final failed = <String>[];
    for (final (i, f) in picked.indexed) {
      if (_cancelled || !mounted) break;
      _skipped = false;
      final label = picked.length == 1
          ? "Uploading ${f.name}"
          : "Uploading ${i + 1} of ${picked.length}: ${f.name}";
      setState(() {
        _progress = label;
        _progressValue = 0;
      });
      String? error;
      try {
        error = await _files.upload(
          folder,
          f.name,
          File(f.path!),
          onProgress: (done, total) => _updateProgress("$label\n", done, total),
          stillWanted: () => !_cancelled && !_skipped,
        );
      } catch (e) {
        error = "$e";
      }
      if (error == null) {
        uploaded++;
      } else if (error != cancelledTransfer) {
        failed.add("${f.name}: $error");
      }
    }
    final cancelled = _cancelled && !_watch.value; // not when the link dropped
    // the picker leaves a copy of every chosen file in the cache
    try {
      await FilePicker.platform.clearTemporaryFiles();
    } catch (_) {}
    _endTransfer();
    if (!mounted) return;

    final parts = [
      "Uploaded $uploaded of ${picked.length}",
      if (cancelled) "cancelled",
      if (failed.isNotEmpty) "${failed.length} failed (${failed.first})",
    ];
    _toast(parts.join(", "));
    if (!_watch.value) await _load(folder);
  }

  // ---------- screen ----------

  void _fileActions(FileEntry e) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(e.name), subtitle: Text(sizeText(e.size))),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text("Save to phone"),
              onTap: () {
                Navigator.pop(sheetContext);
                _download(e.name, save: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text("Open"),
              onTap: () {
                Navigator.pop(sheetContext);
                _download(e.name, save: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  VoidCallback? _tap(FileEntry e) => _transferring
      ? null
      : () => e.isDir ? _load(_join(_path, e.name)) : _fileActions(e);

  Widget _filterBar() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            for (final f in FileFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f.label),
                  selected: f == _filter,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ],
        ),
      );

  Widget _folder() {
    final shown = arrange(
      _entries,
      sortBy: _sortBy,
      ascending: _ascending,
      filter: _filter,
    );
    final note = _truncated
        ? const Padding(
            padding: EdgeInsets.all(16),
            child: Text("Only the first items are shown."),
          )
        : null;
    // a new key per folder and view, so scrolling starts at the top
    final key = ValueKey("$_path:${_view.name}");

    if (shown.isEmpty) {
      return Center(child: Text("No ${_filter.label.toLowerCase()} in this folder."));
    }
    if (_view == FileView.grid) {
      return CustomScrollView(
        key: key,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.85,
              ),
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final e = shown[i];
                return FileTile(
                  key: ValueKey(e.name),
                  entry: e,
                  path: _join(_path, e.name),
                  thumbnails: _previews ? _thumbnails : null,
                  onTap: _tap(e),
                );
              },
            ),
          ),
          if (note != null) SliverToBoxAdapter(child: note),
        ],
      );
    }
    return ListView.builder(
      key: key,
      itemCount: shown.length + (note == null ? 0 : 1),
      itemBuilder: (_, i) {
        if (i == shown.length) return note!;
        final e = shown[i];
        return FileRow(
          key: ValueKey(e.name),
          entry: e,
          compact: _view == FileView.compact,
          onTap: _tap(e),
        )
            .animate()
            .fadeIn(duration: 250.ms, delay: (30 * (i < 12 ? i : 12)).ms)
            .slideX(begin: 0.04, end: 0, curve: Curves.easeOut);
      },
    );
  }

  Widget _sortMenu() => PopupMenuButton<SortBy>(
        icon: const Icon(Icons.sort),
        tooltip: "Sort",
        // picking the current choice again reverses the order
        onSelected: (s) {
          setState(() {
            _ascending = s == _sortBy ? !_ascending : true;
            _sortBy = s;
          });
          _savePrefs();
        },
        itemBuilder: (_) => [
          for (final s in SortBy.values)
            CheckedPopupMenuItem(
              value: s,
              checked: s == _sortBy,
              child: Text(
                s == _sortBy ? "${s.label} ${_ascending ? '↑' : '↓'}" : s.label,
              ),
            ),
        ],
      );

  Widget _viewMenu() => PopupMenuButton<Object>(
        icon: Icon(_view.icon),
        tooltip: "View",
        onSelected: (v) {
          setState(() {
            if (v is FileView) {
              _view = v;
            } else {
              _previews = !_previews;
            }
          });
          _savePrefs();
        },
        itemBuilder: (_) => [
          for (final v in FileView.values)
            CheckedPopupMenuItem<Object>(
              value: v,
              checked: v == _view,
              child: Text(v.label),
            ),
          const PopupMenuDivider(),
          CheckedPopupMenuItem<Object>(
            value: "previews",
            checked: _previews,
            child: const Text("Image previews in grid"),
          ),
        ],
      );

  Widget _body() {
    if (_loading) {
      // First open: the full link loader. Moving between folders: just the bars.
      return _loaded
          ? const Center(child: DeskLoader(label: "Loading folder..."))
          : const LinkLoader(
              title: "Opening shared folders",
              detail: "Asking the laptop which folders are shared...",
            );
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _load(_path),
                child: const Text("Try again"),
              ),
            ],
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _path == "/"
                ? "No shared folders. Add one in the DeskView app on the laptop."
                : "This folder is empty.",
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Column(
      children: [
        _filterBar(),
        Expanded(child: _folder()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back goes up one folder first, and only leaves the screen at the top
      canPop: _path == "/" && !_transferring,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_transferring) _load(_parent(_path));
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_path == "/" ? "Files" : _path),
          actions: [
            _sortMenu(),
            _viewMenu(),
            IconButton(
              icon: const Icon(Icons.upload_file),
              tooltip: "Upload to this folder",
              onPressed: _transferring ? null : _upload,
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: "Refresh",
              onPressed: _transferring
                  ? null
                  : () {
                      _thumbnails.clear();
                      _load(_path);
                    },
            ),
          ],
        ),
        body: LinkGuard(
          watch: _watch,
          child: Column(
          children: [
            if (_transferring) ...[
              LinearProgressIndicator(value: _progressValue),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_progress, maxLines: 3, overflow: TextOverflow.ellipsis),
                    ),
                    if (_batchSize > 1)
                      TextButton(
                        onPressed: _cancelled ? null : _skip,
                        child: const Text("Skip"),
                      ),
                    TextButton(
                      onPressed: _cancelled ? null : _cancel,
                      child: Text(_batchSize > 1 ? "Cancel all" : "Cancel"),
                    ),
                  ],
                ),
              ),
            ],
            Expanded(child: _body()),
          ],
        ),
        ),
      ),
    );
  }
}
