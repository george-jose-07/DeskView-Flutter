// Keeps the phone's and the laptop's text clipboards in step while connected.
// The laptop decides whether this is allowed ("Sync clipboard").
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'rtc_service.dart';

const _maxChars = 32000;

class ClipboardSync {
  RTCDataChannel? _channel;
  Timer? _timer;
  String? _last;
  bool _started = false; // the first reading is only a starting point
  bool _busy = false;
  bool _disposed = false;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final rtc = RtcService.instance;
      if (!rtc.connected) {
        _channel = null;
        return;
      }
      var ch = _channel;
      if (ch == null || ch.state == RTCDataChannelState.RTCDataChannelClosed) {
        ch = await rtc.openChannel("clipboard");
        if (_disposed) {
          await ch.close();
          return;
        }
        ch.onMessage = _receive;
        _channel = ch;
      }
      // Android only lets the app in front read the clipboard; otherwise this is null
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null) return;
      if (_started && text != _last) {
        if (ch.state != RTCDataChannelState.RTCDataChannelOpen) return; // try again next time
        if (text.isNotEmpty && text.length <= _maxChars) {
          await ch.send(RTCDataChannelMessage(jsonEncode({"text": text})));
        }
      }
      _last = text;
      _started = true;
    } catch (_) {
      // not connected yet, or the clipboard is unavailable
    } finally {
      _busy = false;
    }
  }

  Future<void> _receive(RTCDataChannelMessage m) async {
    if (_disposed || m.isBinary) return;
    try {
      final text = (jsonDecode(m.text) as Map)["text"];
      if (text is! String || text.isEmpty) return;
      _last = text; // so it isn't sent straight back
      _started = true;
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _channel?.close();
  }
}
