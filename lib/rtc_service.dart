import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'phone_name.dart';

class RtcService {
  RtcService._();
  static final RtcService instance = RtcService._();

  static const int maxAutoRetries = 5;

  /// The laptop to connect to, picked from the device list
  String? deviceId;

  final ValueNotifier<String> status = ValueNotifier("Not connected");
  final ValueNotifier<Map<String, dynamic>?> stats = ValueNotifier(null);

  bool connected = false;

  RTCPeerConnection? _pc;
  RTCDataChannel? _statsChannel;
  Completer<void>? _connectedCompleter;
  final List<StreamSubscription> _subs = [];
  bool _busy = false;
  bool _manualClose = false; // true when WE closed it, so no auto-retry
  Timer? _retryTimer;
  Timer? _attemptTimer;
  Timer? _stableTimer;
  int _retries = 0;

  /// Chooses which laptop to connect to. Switching laptops ends the old connection.
  Future<void> selectDevice(String id) async {
    if (deviceId != id) await disconnect();
    deviceId = id;
    _retries = 0;
  }

  Future<void> connect() async {
    if (_busy || connected || _pc != null) return;
    _busy = true;
    _manualClose = false;
    _retryTimer?.cancel();
    _connectedCompleter = Completer<void>();
    status.value = "Connecting...";

    try {
      final id = deviceId;
      if (id == null) throw Exception("No device selected");
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception("Not logged in");
      final idToken = await user.getIdToken();

      // Unique id for this attempt. The laptop uses it to tell attempts apart,
      // so a new attempt can never be confused with an old one.
      final sessionId =
          "${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}";

      final callRef = FirebaseFirestore.instance.collection("calls").doc(id);

      final pc = await createPeerConnection({
        "iceServers": [
          {"urls": "stun:stun.l.google.com:19302"},
        ]
      });
      _pc = pc;

      pc.onConnectionState = (state) {
        if (!identical(_pc, pc)) return; // ignore events from an older connection
        switch (state) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            connected = true;
            _attemptTimer?.cancel();
            // Forget earlier failures only once the connection has stayed up
            // for a minute. Otherwise two phones taking the connection from
            // each other would reconnect forever and burn the Firestore quota.
            _stableTimer?.cancel();
            _stableTimer = Timer(const Duration(seconds: 60), () => _retries = 0);
            status.value = "Connected";
            if (!_connectedCompleter!.isCompleted) {
              _connectedCompleter!.complete();
            }
            break;
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
            connected = false;
            stats.value = null;
            _stableTimer?.cancel();
            _scheduleRetry("Disconnected");
            break;
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            status.value = "Connection unstable...";
            break;
          default:
            break;
        }
      };

      // The first channel must exist BEFORE the offer is created.
      // Later channels ("screen", "control") are added without a new handshake.
      _statsChannel =
      await pc.createDataChannel("stats", RTCDataChannelInit());
      _statsChannel!.onMessage = (message) {
        if (!message.isBinary) {
          stats.value = jsonDecode(message.text) as Map<String, dynamic>;
        }
      };

      // If nothing connects within 45 seconds (e.g. laptop switched off), retry
      _attemptTimer?.cancel();
      _attemptTimer = Timer(const Duration(seconds: 45), () {
        if (identical(_pc, pc) && !connected) {
          _scheduleRetry("Laptop not responding");
        }
      });

      // Listen for the answer first, then send the offer.
      // The laptop's own network addresses come inside its answer.
      bool answerSet = false;
      _subs.add(callRef.snapshots().listen((snap) async {
        final data = snap.data();
        if (!identical(_pc, pc)) return;
        if (data?["rejectedFor"] == sessionId) {
          // declined on the laptop: stop, don't keep asking
          await disconnect();
          status.value = "Declined on the laptop. Tap Reconnect to try again.";
          return;
        }
        if (data?["pendingFor"] == sessionId && data?["answerFor"] != sessionId && !connected) {
          status.value = "Waiting for approval on the laptop...";
        }
        if (data != null &&
            data["answer"] != null &&
            data["answerFor"] == sessionId &&
            !answerSet) {
          answerSet = true;
          await pc.setRemoteDescription(RTCSessionDescription(
            data["answer"]["sdp"],
            data["answer"]["type"],
          ));
        }
      }));

      // Wait until the phone has found all its network addresses, then send
      // them inside the offer in ONE write (no per-candidate documents).
      final gatheringDone = Completer<void>();
      pc.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
            !gatheringDone.isCompleted) {
          gatheringDone.complete();
        }
      };

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await gatheringDone.future
          .timeout(const Duration(seconds: 6), onTimeout: () {});
      final full = await pc.getLocalDescription();

      final phoneName = await loadPhoneName();
      await callRef.set({
        "offer": {
          "sdp": full?.sdp ?? offer.sdp,
          "type": full?.type ?? offer.type,
        },
        "idToken": idToken, // the laptop verifies this before answering
        "sessionId": sessionId,
        "clientName": phoneName, // so the laptop can show which phone is connecting
      });
    } catch (e) {
      status.value = "Error: $e";
    } finally {
      _busy = false;
    }
  }

  void _scheduleRetry(String reason) {
    if (_manualClose) return;
    _retryTimer?.cancel();
    if (_retries >= maxAutoRetries) {
      // Stop here so a switched-off laptop (or a second phone taking over)
      // doesn't keep writing to Firestore
      status.value = "$reason. Tap Reconnect to try again.";
      return;
    }
    final delay = Duration(seconds: min(3 * (_retries + 1), 15));
    _retries++;
    status.value = "$reason - retrying in ${delay.inSeconds}s...";
    _retryTimer = Timer(delay, () {
      if (!_manualClose) _restart();
    });
  }

  /// Opens an extra channel (e.g. "screen") on the existing connection.
  Future<RTCDataChannel> openChannel(String label) async {
    if (_pc == null) await connect();
    await _connectedCompleter!.future.timeout(const Duration(seconds: 40));
    return _pc!.createDataChannel(label, RTCDataChannelInit());
  }

  Future<void> disconnect() async {
    _manualClose = true;
    _retryTimer?.cancel();
    _attemptTimer?.cancel();
    _stableTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();

    final pc = _pc;
    final statsChannel = _statsChannel;
    // Clear these first so late events from the old connection are ignored
    _pc = null;
    _statsChannel = null;
    connected = false;
    stats.value = null;
    status.value = "Not connected";

    await statsChannel?.close();
    await pc?.close();
  }

  Future<void> _restart() async {
    await disconnect();
    await connect();
  }

  /// The Reconnect button: starts over and resets the retry counter.
  Future<void> reconnect() async {
    _retries = 0;
    await _restart();
  }
}