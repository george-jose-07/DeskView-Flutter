import 'dart:async';
import 'dart:convert';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'rtc_service.dart';

/// Asks the laptop read-only questions over the "info" channel.
class InfoClient {
  RTCDataChannel? _channel;
  Completer<void>? _hello;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  int _next = 0;
  bool _ready = false;
  int _generation = 0; // goes up on every open/close, to drop stale attempts

  bool get isReady => _ready;

  Future<void> open() async {
    close();
    final generation = _generation;
    final ch = await RtcService.instance.openChannel("info");
    if (generation != _generation) {
      ch.close();
      throw Exception("The connection was reset");
    }
    ch.onMessage = _onMessage;
    _channel = ch;
    // Say "hello" until the laptop answers, so nothing is sent before the channel is open
    for (var i = 0; i < 20; i++) {
      if (generation != _generation) throw Exception("The connection was reset");
      _hello = Completer<void>();
      try {
        ch.send(RTCDataChannelMessage(jsonEncode({"op": "hello"})));
      } catch (_) {}
      try {
        await _hello!.future.timeout(const Duration(milliseconds: 600));
        if (generation != _generation) break;
        _ready = true;
        return;
      } catch (_) {}
    }
    throw Exception("The laptop did not answer");
  }

  Future<Map<String, dynamic>> ask(
      String op, {
        Map<String, dynamic>? args,
        Duration timeout = const Duration(seconds: 30),
      }) {
    final id = "${DateTime.now().microsecondsSinceEpoch}-${_next++}";
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _channel!.send(RTCDataChannelMessage(jsonEncode({"op": op, "id": id, ...?args})));
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw Exception("No response from the laptop");
    });
  }

  void _onMessage(RTCDataChannelMessage m) {
    if (m.isBinary) return;
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(m.text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (msg["op"] == "hello") {
      if (_hello != null && !_hello!.isCompleted) _hello!.complete();
      return;
    }
    final waiting = _pending.remove(msg["id"]);
    if (waiting == null) return;
    if (msg["op"] == "error") {
      waiting.completeError(Exception(msg["message"] ?? "Something went wrong"));
    } else {
      waiting.complete(msg);
    }
  }

  void close() {
    _generation++;
    _ready = false;
    _channel?.close();
    _channel = null;
    // Fail anything still waiting, so the screen doesn't sit on a spinner
    final waiting = _pending.values.toList();
    _pending.clear();
    for (final c in waiting) {
      c.completeError(Exception("The connection was reset"));
    }
  }
}