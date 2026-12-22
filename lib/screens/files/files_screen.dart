import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../dashboard/connecting_screen.dart' show describeError;
import '../../widgets/desk_loader.dart';
import '../../services/link_watch.dart';
import '../../services/rtc_service.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  final _watch = LinkWatch(); // true when the connection to the laptop has dropped
  bool _wasLost = false;
  RTCDataChannel? _channel;
  String _path = "/";
  List<Map<String, dynamic>> _entries = [];
  bool _truncated = false;
  bool _loading = true;
  bool _loaded = false; // true once a folder has been listed: later loads are short
  String _error = "";

  // One transfer (download or upload) at a time
  bool _transferring = false;
  String _progress = "";
  double? _progressValue;
  int _lastProgressMs = 0;

  Completer<void>? _hello;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  int _nextId = 0;

  String? _transferId;
  Completer<String?>? _transferDone; // null = success, otherwise an error message
  IOSink? _sink;
  int _received = 0;
  int _total = 0;
  int _uploadAcked = 0;

  @override
  void initState() {
    super.initState();
    _watch.addListener(_onLinkChange);
    _open();
  }

  @override
  void dispose() {
    _watch.dispose();
    _sink?.close();
    _channel?.close();
    super.dispose();
  }

  String _newId() => "${DateTime.now().microsecondsSinceEpoch}-${_nextId++}";

  // ---------- connection ----------

  // A dropped connection ends any transfer; after a reconnect the folder is
  // opened again on a new channel, in the same place as before.
  void _onLinkChange() {
    if (!mounted) return;
    if (_watch.value) {
      _wasLost = true;
      _finish("The connection was lost");
    } else if (_wasLost) {
      _wasLost = false;
      _channel?.close();
      _channel = null;
      setState(() {
        _loading = true;
        _error = "";
      });
      _open(path: _path);
    }
  }

  Future<void> _open({String path = "/"}) async {
    try {
      final ch = await RtcService.instance.openChannel("files");
      ch.onMessage = _onMessage;
      _channel = ch;
      await _waitUntilReady();
      await _load(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  /// Says "hello" until the laptop answers, so nothing is sent before the channel is open.
  Future<void> _waitUntilReady() async {
    for (var i = 0; i < 20; i++) {
      _hello = Completer<void>();
      try {
        _channel!.send(RTCDataChannelMessage(jsonEncode({"op": "hello"})));
      } catch (_) {}
      try {
        await _hello!.future.timeout(const Duration(milliseconds: 600));
        return;
      } catch (_) {}
    }
    throw Exception("The laptop did not answer");
  }

  void _send(Map<String, dynamic> msg) {
    _channel?.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> body) {
    final id = _newId();
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _send({...body, "id": id});
    return c.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pending.remove(id);
      throw Exception("No response from the laptop");
    });
  }

  void _onMessage(RTCDataChannelMessage m) {
    if (m.isBinary) {
      final sink = _sink;
      if (sink != null) {
        sink.add(m.binary);
        _received += m.binary.length;
        _updateProgress("Downloading", _received, _total);
      }
      return;
    }
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(m.text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final id = msg["id"] as String?;
    switch (msg["op"]) {
      case "hello":
        if (_hello != null && !_hello!.isCompleted) _hello!.complete();
        break;
      case "list":
        _pending.remove(id)?.complete(msg);
        break;
      case "file_start":
        if (id == _transferId) _total = (msg["size"] as num).toInt();
        break;
      case "file_end":
        if (id == _transferId) {
          final sent = (msg["size"] as num).toInt();
          _finish(_received == sent ? null : "The download was incomplete");
        }
        break;
      case "ack":
        if (id == _transferId) _uploadAcked = (msg["received"] as num).toInt();
        break;
      case "upload_done":
        if (id == _transferId) _finish(null);
        break;
      case "error":
        final text = (msg["message"] ?? "Something went wrong").toString();
        final waiting = _pending.remove(id);
        if (waiting != null) {
          waiting.complete(msg);
        } else if (id == _transferId) {
          _finish(text);
        }
        break;
    }
  }

  void _finish(String? error) {
    final done = _transferDone;
    if (done != null && !done.isCompleted) done.complete(error);
  }

  // ---------- browsing ----------

  Future<void> _load(String path) async {
    setState(() {
      _loading = true;
      _error = "";
    });
    try {
      final reply = await _request({"op": "list", "path": path});
      if (reply["op"] == "error") throw Exception(reply["message"]);
      final list = (reply["entries"] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (!mounted) return;
      setState(() {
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

  String _sizeText(int bytes) {
    if (bytes < 1024) return "$bytes B";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(0)} KB";
    if (bytes < 1024 * 1024 * 1024) {
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    }
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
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
          ? "$verb ${_sizeText(done)} of ${_sizeText(total)}"
          : "$verb ${_sizeText(done)}";
    });
  }

  void _endTransfer() {
    _transferId = null;
    if (!mounted) return;
    setState(() {
      _transferring = false;
      _progress = "";
      _progressValue = null;
    });
  }

  Future<void> _download(String name, {required bool save}) async {
    if (_transferring) return;
    final dir = await getTemporaryDirectory();
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), "_");
    final file = File("${dir.path}${Platform.pathSeparator}$safe");

    final id = _newId();
    _transferId = id;
    _transferDone = Completer<String?>();
    _received = 0;
    _total = 0;
    _sink = file.openWrite();
    setState(() {
      _transferring = true;
      _progress = "Downloading $name...";
      _progressValue = null;
    });

    _send({"op": "download", "id": id, "path": _join(_path, name)});
    final error = await _transferDone!.future.timeout(
      const Duration(minutes: 30),
      onTimeout: () => "The download timed out",
    );

    final sink = _sink;
    _sink = null;
    await sink?.flush();
    await sink?.close();
    _endTransfer();

    if (error != null) {
      if (await file.exists()) await file.delete();
      _toast(error);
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
    if (_transferring) return;
    if (_path == "/") {
      _toast("Open a shared folder first, then upload into it.");
      return;
    }
    final result = await FilePicker.platform.pickFiles();
    final picked =
    (result == null || result.files.isEmpty) ? null : result.files.first;
    final path = picked?.path;
    if (picked == null || path == null) return;

    final file = File(path);
    final size = await file.length();
    final id = _newId();
    _transferId = id;
    _transferDone = Completer<String?>();
    _uploadAcked = 0;
    setState(() {
      _transferring = true;
      _progress = "Uploading ${picked.name}...";
      _progressValue = 0;
    });

    _send({
      "op": "upload_start",
      "id": id,
      "path": _path,
      "name": picked.name,
      "size": size,
    });

    final raf = await file.open();
    var sent = 0;
    try {
      while (sent < size && !_transferDone!.isCompleted) {
        // Keep at most 1 MB on the way without an acknowledgement
        while (sent - _uploadAcked > 1024 * 1024 && !_transferDone!.isCompleted) {
          await Future.delayed(const Duration(milliseconds: 20));
        }
        final chunk = await raf.read(16 * 1024);
        if (chunk.isEmpty) break;
        _channel!.send(RTCDataChannelMessage.fromBinary(chunk));
        sent += chunk.length;
        _updateProgress("Uploading", sent, size);
      }
    } finally {
      await raf.close();
    }
    if (!_transferDone!.isCompleted) _send({"op": "upload_end", "id": id});
    final error = await _transferDone!.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () => "The laptop did not confirm the upload",
    );
    _endTransfer();

    if (error != null) {
      _toast(error);
      return;
    }
    _toast("Uploaded ${picked.name}");
    await _load(_path);
  }

  // ---------- screen ----------

  void _fileActions(String name, int size) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(name), subtitle: Text(_sizeText(size))),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text("Save to phone"),
              onTap: () {
                Navigator.pop(sheetContext);
                _download(name, save: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text("Open"),
              onTap: () {
                Navigator.pop(sheetContext);
                _download(name, save: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Map<String, dynamic> e) {
    final isDir = e["dir"] == true;
    final name = (e["name"] ?? "").toString();
    final size = (e["size"] as num?)?.toInt() ?? 0;
    return ListTile(
      leading: Icon(isDir ? Icons.folder : Icons.insert_drive_file_outlined),
      title: Text(name),
      subtitle: isDir ? null : Text(_sizeText(size)),
      onTap: _transferring
          ? null
          : () => isDir ? _load(_join(_path, name)) : _fileActions(name, size),
    );
  }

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
    return ListView(
      // a new key per folder, so each folder's rows reveal again
      key: ValueKey(_path),
      children: [
        for (final (i, e) in _entries.indexed)
          _row(e)
              .animate()
              .fadeIn(duration: 250.ms, delay: (30 * (i < 12 ? i : 12)).ms)
              .slideX(begin: 0.04, end: 0, curve: Curves.easeOut),
        if (_truncated)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text("Only the first items are shown."),
          ),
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
            IconButton(
              icon: const Icon(Icons.upload_file),
              tooltip: "Upload to this folder",
              onPressed: _transferring ? null : _upload,
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: "Refresh",
              onPressed: _transferring ? null : () => _load(_path),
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
                padding: const EdgeInsets.all(8),
                child: Text(_progress),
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
