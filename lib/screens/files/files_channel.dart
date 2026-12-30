import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../services/rtc_service.dart';

/// Result of a transfer that the user cancelled
const cancelledTransfer = 'Cancelled';

typedef Progress = void Function(int done, int total);

/// The "files" data channel: folder listing, downloads and uploads.
///
/// File bytes carry no id, so only one transfer can run at a time. Transfers
/// wait in a queue; ones the user asked for go ahead of thumbnails.
class FilesChannel {
  RTCDataChannel? _channel;
  Completer<void>? _hello;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  final List<Future<void> Function()> _urgent = [];
  final List<Future<void> Function()> _background = [];
  bool _pumping = false;

  // The running transfer
  String? _id;
  Completer<String?>? _done; // null = success, otherwise an error message
  bool _userTransfer = false;
  IOSink? _sink;
  int _received = 0;
  int _total = 0;
  int _acked = 0;
  Progress? _onProgress;

  String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  // ---------- connection ----------

  /// Opens a fresh channel, replacing any old one.
  Future<void> open() async {
    final old = _channel;
    _channel = null;
    old?.onMessage = null; // late data from the old channel must be ignored
    await old?.close();

    final ch = await RtcService.instance.openChannel('files');
    if (_closed) {
      await ch.close();
      return;
    }
    ch.onMessage = _onMessage;
    _channel = ch;

    // Say "hello" until the laptop answers, so nothing is sent too early
    for (var i = 0; i < 20; i++) {
      _hello = Completer<void>();
      try {
        _send({'op': 'hello'});
      } catch (_) {}
      try {
        await _hello!.future.timeout(const Duration(milliseconds: 600));
        return;
      } catch (_) {}
    }
    throw Exception('The laptop did not answer');
  }

  void close() {
    _closed = true;
    _urgent.clear();
    _background.clear();
    fail('Closed');
    _channel?.onMessage = null;
    _channel?.close();
    _channel = null;
  }

  void _send(Map<String, dynamic> msg) {
    final ch = _channel;
    if (ch == null) throw Exception('Not connected');
    ch.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  Future<Map<String, dynamic>> request(Map<String, dynamic> body) {
    final id = _newId();
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _send({...body, 'id': id});
    return c.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pending.remove(id);
      throw Exception('No response from the laptop');
    });
  }

  void _onMessage(RTCDataChannelMessage m) {
    if (m.isBinary) {
      final sink = _sink;
      if (sink != null) {
        sink.add(m.binary);
        _received += m.binary.length;
        _onProgress?.call(_received, _total);
      }
      return;
    }
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(m.text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final id = msg['id'] as String?;
    switch (msg['op']) {
      case 'hello':
        if (_hello != null && !_hello!.isCompleted) _hello!.complete();
      case 'list':
        _pending.remove(id)?.complete(msg);
      case 'file_start':
        if (id == _id) _total = (msg['size'] as num).toInt();
      case 'file_end':
        if (id == _id) {
          final sent = (msg['size'] as num).toInt();
          fail(_received == sent ? null : 'The download was incomplete');
        }
      case 'ack':
        if (id == _id) _acked = (msg['received'] as num).toInt();
      case 'upload_done':
        if (id == _id) fail(null);
      case 'error':
        final waiting = _pending.remove(id);
        if (waiting != null) {
          waiting.complete(msg);
        } else if (id == _id) {
          fail((msg['message'] ?? 'Something went wrong').toString());
        }
    }
  }

  /// Ends the running transfer with [error] (null means success).
  void fail(String? error) {
    final done = _done;
    if (done != null && !done.isCompleted) done.complete(error);
  }

  /// Stops the running transfer if the user started it. Thumbnails are left alone.
  void cancel() {
    if (_userTransfer) fail(cancelledTransfer);
  }

  // ---------- queue ----------

  Future<T> _enqueue<T>(Future<T> Function() job, {required bool urgent}) {
    final result = Completer<T>();
    (urgent ? _urgent : _background).add(() async {
      try {
        result.complete(await job());
      } catch (e, s) {
        result.completeError(e, s);
      }
    });
    _pump();
    return result.future;
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    while (_urgent.isNotEmpty || _background.isNotEmpty) {
      await (_urgent.isNotEmpty ? _urgent : _background).removeAt(0)();
    }
    _pumping = false;
  }

  /// The only way to stop the laptop mid-transfer with the messages it is known
  /// to understand is to close the channel, so open a new one afterwards.
  Future<void> _abort(String op, String id) async {
    try {
      // A laptop app that supports this can delete a half-written file
      _send({'op': op, 'id': id});
    } catch (_) {}
    try {
      await open();
    } catch (_) {} // the next request will report the problem
  }

  // ---------- transfers ----------

  /// Returns null on success. [stillWanted] is checked when the job's turn comes.
  Future<String?> download(
    String remotePath,
    File target, {
    Progress? onProgress,
    bool background = false,
    bool Function()? stillWanted,
  }) {
    return _enqueue(urgent: !background, () async {
      if (_closed || stillWanted?.call() == false) return cancelledTransfer;
      final id = _newId();
      final sink = target.openWrite();
      _id = id;
      _done = Completer<String?>();
      _userTransfer = !background;
      _received = 0;
      _total = 0;
      _onProgress = onProgress;
      _sink = sink;

      String? error;
      var timedOut = false;
      try {
        _send({'op': 'download', 'id': id, 'path': remotePath});
        error = await _done!.future.timeout(
          background ? const Duration(seconds: 30) : const Duration(minutes: 30),
          onTimeout: () {
            timedOut = true;
            return 'The download timed out';
          },
        );
      } catch (e) {
        error = '$e';
      }

      _sink = null;
      _onProgress = null;
      _id = null;
      _userTransfer = false;
      await sink.flush();
      await sink.close();
      // Leftover bytes would end up in the next file, so start a clean channel
      if (!_closed && (timedOut || error == cancelledTransfer)) {
        await _abort('download_cancel', id);
      }
      if (error != null && await target.exists()) await target.delete();
      return error;
    });
  }

  /// Returns null on success.
  Future<String?> upload(
    String folder,
    String name,
    File file, {
    required Progress onProgress,
    required bool Function() stillWanted,
  }) {
    return _enqueue(urgent: true, () async {
      final size = await file.length();
      // checked after the await, so a Cancel tapped during it is not lost
      if (_closed || !stillWanted()) return cancelledTransfer;
      final id = _newId();
      final done = Completer<String?>();
      _id = id;
      _done = done;
      _userTransfer = true;
      _acked = 0;

      RandomAccessFile? raf;
      String? error;
      try {
        _send({'op': 'upload_start', 'id': id, 'path': folder, 'name': name, 'size': size});
        raf = await file.open();
        var sent = 0;
        while (sent < size && !done.isCompleted) {
          // Keep at most 1 MB on the way without an acknowledgement
          while (sent - _acked > 1024 * 1024 && !done.isCompleted) {
            await Future.delayed(const Duration(milliseconds: 20));
          }
          if (done.isCompleted) break;
          final chunk = await raf.read(16 * 1024);
          if (chunk.isEmpty || done.isCompleted) break;
          await _channel!.send(RTCDataChannelMessage.fromBinary(chunk));
          sent += chunk.length;
          onProgress(sent, size);
        }
        if (!done.isCompleted) _send({'op': 'upload_end', 'id': id});
        error = await done.future.timeout(
          const Duration(seconds: 60),
          onTimeout: () => 'The laptop did not confirm the upload',
        );
      } catch (e) {
        error = '$e';
      } finally {
        await raf?.close();
      }

      _id = null;
      _userTransfer = false;
      if (!_closed && error == cancelledTransfer) await _abort('upload_cancel', id);
      return error;
    });
  }
}
