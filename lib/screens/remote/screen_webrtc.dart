import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../dashboard/connecting_screen.dart' show describeError;
import '../../widgets/desk_loader.dart';
import '../../services/link_watch.dart';
import '../../services/rtc_service.dart';

/// Reads the picture size straight from a JPEG, without decoding it.
Size? _jpegSize(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = b[i + 1];
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0xD9) return null;
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    final length = (b[i + 2] << 8) | b[i + 3];
    final isFrameHeader = marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isFrameHeader) {
      final height = (b[i + 5] << 8) | b[i + 6];
      final width = (b[i + 7] << 8) | b[i + 8];
      if (width > 0 && height > 0) return Size(width.toDouble(), height.toDouble());
      return null;
    }
    i += 2 + length;
  }
  return null;
}

enum _Fit { contain, fill, stretch }

class ScreenWebRTCScreen extends StatefulWidget {
  const ScreenWebRTCScreen({super.key});

  @override
  State<ScreenWebRTCScreen> createState() => _ScreenWebRTCScreenState();
}

class _ScreenWebRTCScreenState extends State<ScreenWebRTCScreen> {
  final _watch = LinkWatch(); // true when the connection to the laptop has dropped
  bool _wasLost = false;
  Timer? _frameTimer; // gives up if no picture ever arrives
  RTCDataChannel? screenChannel;
  RTCDataChannel? controlChannel;
  Uint8List? latestFrame;
  Size frameSize = const Size(16, 9); // the real shape of the frames, read from each one
  String error = "";

  String quality = "medium";   // auto / low / medium / high / ultra, as the laptop reports it
  int? shownWidth;             // picture width the laptop is sending right now
  List<Map<String, dynamic>> monitors = []; // index 0 = all screens together
  int monitor = -1;            // the screen being viewed

  String info = "";            // live readout: frames per second and frame size
  int _frames = 0;
  int _bytes = 0;
  Timer? _infoTimer;

  // The picture fit is chosen per laptop screen (and remembered), because screens
  // have different shapes: a wide monitor needs a different fit than a laptop panel.
  final Map<int, _Fit> _fitByMonitor = {};
  _Fit get fit => _fitByMonitor[monitor] ?? _Fit.contain;
  bool _autoLandscape = false; // the phone itself is held sideways
  bool get _wide => landscape || _autoLandscape;
  bool landscape = false;      // horizontal, full-screen view

  // View only is stored on the device in Firebase and enforced by the laptop
  bool viewOnly = false;
  bool viewOnlyLocked = false; // set on the laptop; the phone can't change it then
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _deviceSub;

  bool dragMode = false;       // one finger holds the left mouse button
  int? _dragPointer;           // the finger that is currently holding it

  Size _area = Size.zero;      // the space the picture can use, for touch mapping
  final TextEditingController _textController = TextEditingController();
  int _lastMoveMs = 0;

  @override
  void initState() {
    super.initState();
    _watch.addListener(_onLinkChange);
    open();
    _watchDevice();
    _infoTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_frames == 0) {
          info = "no new frames";
        } else {
          final kb = (_bytes / _frames / 1024).round();
          info = "$_frames fps · $kb KB${shownWidth != null ? " · ${shownWidth}px" : ""}";
        }
        _frames = 0;
        _bytes = 0;
      });
    });
  }

  Future<void> open() async {
    try {
      final screen = await RtcService.instance.openChannel("screen");
      screen.onMessage = (message) {
        if (!mounted) return;
        if (message.isBinary) {
          _frames++;
          _bytes += message.binary.length;
          final size = _jpegSize(message.binary);
          setState(() {
            latestFrame = message.binary;
            if (size != null) frameSize = size;
          });
        } else {
          _onScreenInfo(message.text);
        }
      };
      screenChannel = screen;

      controlChannel = await RtcService.instance.openChannel("control");

      _frameTimer?.cancel();
      _frameTimer = Timer(const Duration(seconds: 15), () {
        if (mounted && latestFrame == null && error.isEmpty) {
          setState(() => error = "The connection opened, but the laptop sent no picture. "
              "Check that remote access is still on, then try again.");
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = describeError(e));
    }
  }

  // Starts over after an error: closes anything half-open, then opens again
  void _retry() {
    screenChannel?.close();
    controlChannel?.close();
    screenChannel = null;
    controlChannel = null;
    setState(() {
      error = "";
      latestFrame = null; // shows the loader until the new picture arrives
    });
    open();
  }

  // The channels belong to the old connection, so after a reconnect open new ones
  void _onLinkChange() {
    if (!mounted) return;
    if (_watch.value) {
      _wasLost = true;
      releaseDrag();
    } else if (_wasLost) {
      _wasLost = false;
      _retry();
    }
  }

  // The laptop tells us which screens exist and what quality it is sending
  void _onScreenInfo(String text) {
    try {
      final msg = jsonDecode(text) as Map<String, dynamic>;
      if (msg["type"] != "screen_info") return;
      setState(() {
        monitors = (msg["monitors"] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        monitor = (msg["monitor"] as num).toInt();
        quality = (msg["preset"] ?? quality).toString();
        shownWidth = (msg["width"] as num?)?.toInt();
      });
      _loadFit(monitor);
    } catch (_) {}
  }

  // ---------- view only (stored in Firebase on this laptop's record) ----------

  void _watchDevice() {
    final id = RtcService.instance.deviceId;
    if (id == null) return;
    _deviceSub = FirebaseFirestore.instance
        .collection("devices")
        .doc(id)
        .snapshots()
        .listen((snap) {
      final d = snap.data();
      if (d == null || !mounted) return;
      setState(() {
        viewOnly = d["view_only"] == true;
        viewOnlyLocked = d["view_only_locked"] == true;
        if (viewOnly) dragMode = false;
      });
      if (viewOnly) _dragPointer = null;
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggleViewOnly() async {
    final id = RtcService.instance.deviceId;
    if (id == null) return;
    if (viewOnlyLocked) {
      _toast("View only is locked from the laptop. Change it in the DeskView app there.");
      return;
    }
    final next = !viewOnly;
    setState(() {
      viewOnly = next;
      if (next) dragMode = false;
    });
    try {
      await FirebaseFirestore.instance
          .collection("devices")
          .doc(id)
          .update({"view_only": next});
    } catch (e) {
      if (!mounted) return;
      setState(() => viewOnly = !next);
      _toast("Could not change view only: $e");
    }
  }

  // ---------- sending ----------

  void send(Map<String, dynamic> msg) {
    final type = msg["type"];
    // In view-only mode only the picture settings may go out
    if (viewOnly && type != "quality" && type != "monitor") return;
    final ch = controlChannel;
    if (ch == null) {
      debugPrint("Control channel not ready yet");
      return;
    }
    try {
      ch.send(RTCDataChannelMessage(jsonEncode(msg)));
    } catch (e) {
      debugPrint("Control send failed: $e");
    }
  }

  // ---------- fitting the picture and mapping touches ----------

  Rect _pictureRect(Size area) {
    if (fit == _Fit.stretch || frameSize.width <= 0 || frameSize.height <= 0) {
      return Offset.zero & area;
    }
    final scaleW = area.width / frameSize.width;
    final scaleH = area.height / frameSize.height;
    final bigger = scaleW > scaleH ? scaleW : scaleH;
    final smaller = scaleW < scaleH ? scaleW : scaleH;
    final scale = fit == _Fit.fill ? bigger : smaller;
    final w = frameSize.width * scale;
    final h = frameSize.height * scale;
    return Rect.fromLTWH((area.width - w) / 2, (area.height - h) / 2, w, h);
  }

  // Turns a touch position into a 0..1 fraction of the picture itself (not of the black bars)
  Offset? toFraction(Offset local, {bool allowOutside = true}) {
    final r = _pictureRect(_area);
    if (r.width <= 0 || r.height <= 0) return null;
    final fx = (local.dx - r.left) / r.width;
    final fy = (local.dy - r.top) / r.height;
    if (!allowOutside && (fx < 0 || fx > 1 || fy < 0 || fy > 1)) return null;
    return Offset(fx.clamp(0.0, 1.0).toDouble(), fy.clamp(0.0, 1.0).toDouble());
  }

  // ---------- normal mode: tap, long-press, move, scroll ----------

  void onTapUp(TapUpDetails d) {
    final p = toFraction(d.localPosition, allowOutside: false);
    if (p != null) {
      send({"type": "click", "button": "left", "x": p.dx, "y": p.dy});
    }
  }

  void onLongPress(LongPressStartDetails d) {
    final p = toFraction(d.localPosition, allowOutside: false);
    if (p != null) {
      send({"type": "click", "button": "right", "x": p.dx, "y": p.dy});
    }
  }

  void onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2) {
      // Two fingers: scroll
      send({"type": "scroll", "dy": d.focalPointDelta.dy * 6});
      return;
    }
    // One finger: move the cursor, at most ~25 times per second
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastMoveMs < 40) return;
    _lastMoveMs = now;
    final p = toFraction(d.localFocalPoint);
    if (p != null) send({"type": "move", "x": p.dx, "y": p.dy});
  }

  // ---------- drag mode: touch = press, move = drag, lift = release ----------

  void onDragDown(PointerDownEvent e) {
    if (_dragPointer != null) return; // extra fingers are ignored
    final p = toFraction(e.localPosition, allowOutside: false);
    if (p == null) return;
    _dragPointer = e.pointer;
    send({"type": "mousedown", "button": "left", "x": p.dx, "y": p.dy});
  }

  void onDragMove(PointerMoveEvent e) {
    if (e.pointer != _dragPointer) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastMoveMs < 30) return;
    _lastMoveMs = now;
    final p = toFraction(e.localPosition);
    if (p != null) send({"type": "move", "x": p.dx, "y": p.dy});
  }

  void onDragEnd(PointerEvent e) {
    if (e.pointer != _dragPointer) return;
    _dragPointer = null;
    final p = toFraction(e.localPosition); // finish exactly where the finger lifted
    if (p != null) send({"type": "move", "x": p.dx, "y": p.dy});
    send({"type": "mouseup", "button": "left"});
  }

  void releaseDrag() {
    if (_dragPointer != null) {
      _dragPointer = null;
      send({"type": "mouseup", "button": "left"});
    }
  }

  void toggleDragMode() {
    releaseDrag();
    setState(() => dragMode = !dragMode);
    _toast(dragMode
        ? "Drag mode ON: one finger holds the left button and drags."
        : "Drag mode off.");
  }

  // ---------- horizontal (landscape) view ----------

  // Hides the status and navigation bars in horizontal view, shows them otherwise
  Future<void> _applyUiMode() async {
    if (_wide) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values);
    }
  }

  // The button: locks the phone into horizontal view (or lets it turn freely again)
  Future<void> _setLandscape(bool on) async {
    setState(() => landscape = on);
    await SystemChrome.setPreferredOrientations(on
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : DeviceOrientation.values);
    await _applyUiMode();
  }

  // ---------- menus ----------

  Future<void> _loadFit(int index) async {
    if (_fitByMonitor.containsKey(index)) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString("screen_fit_$index");
    for (final f in _Fit.values) {
      if (f.name == saved && mounted) {
        setState(() => _fitByMonitor[index] = f);
        return;
      }
    }
  }

  Future<void> _saveFit(int index, _Fit f) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString("screen_fit_$index", f.name);
  }

  void _onMenu(String value) {
    if (value.startsWith("q:")) {
      final preset = value.substring(2);
      setState(() => quality = preset);
      send({"type": "quality", "preset": preset});
    } else if (value.startsWith("fit:")) {
      final chosen = _Fit.values.firstWhere(
        (f) => "fit:${f.name}" == value,
        orElse: () => _Fit.contain,
      );
      setState(() => _fitByMonitor[monitor] = chosen);
      _saveFit(monitor, chosen);
    }
  }

  List<Widget> _toolButtons({bool inOverlay = false}) {
    return [
      if (inOverlay && !viewOnly)
        IconButton(
          icon: const Icon(Icons.keyboard),
          tooltip: "Keyboard and shortcuts",
          onPressed: _openKeyboardSheet,
        ),
      // Only shown when the laptop has two or more screens
      if (monitors.length > 2)
        PopupMenuButton<int>(
          icon: const Icon(Icons.desktop_windows),
          tooltip: "Screen",
          initialValue: monitor,
          onSelected: (index) {
            setState(() => monitor = index);
            send({"type": "monitor", "index": index});
          },
          itemBuilder: (_) => <PopupMenuEntry<int>>[
            for (final m in monitors)
              PopupMenuItem<int>(
                value: (m["index"] as num).toInt(),
                child: Text((m["index"] as num).toInt() == 0
                    ? "All screens"
                    : "Screen ${m['index']} (${m['width']}×${m['height']})"),
              ),
          ],
        ),
      if (!viewOnly)
        IconButton(
          icon: Icon(dragMode ? Icons.pan_tool : Icons.pan_tool_outlined),
          color: dragMode ? Colors.orange : null,
          tooltip: "Drag mode",
          onPressed: toggleDragMode,
        ),
      IconButton(
        icon: Icon(viewOnly ? Icons.visibility : Icons.touch_app),
        color: viewOnly ? Colors.orange : null,
        tooltip: viewOnlyLocked
            ? "View only (locked from the laptop)"
            : (viewOnly ? "View only is on" : "Turn on view only"),
        onPressed: _toggleViewOnly,
      ),
      IconButton(
        icon: Icon(landscape ? Icons.stay_current_portrait : Icons.screen_rotation),
        tooltip: landscape ? "Vertical view" : "Horizontal view",
        onPressed: () => _setLandscape(!landscape),
      ),
      PopupMenuButton<String>(
        icon: const Icon(Icons.tune),
        tooltip: "Quality and picture",
        onSelected: _onMenu,
        itemBuilder: (_) => <PopupMenuEntry<String>>[
          const PopupMenuItem<String>(enabled: false, child: Text("Quality")),
          CheckedPopupMenuItem<String>(
              value: "q:auto",
              checked: quality == "auto",
              child: const Text("Auto (follows your connection)")),
          CheckedPopupMenuItem<String>(
              value: "q:low", checked: quality == "low", child: const Text("Low (fastest)")),
          CheckedPopupMenuItem<String>(
              value: "q:medium", checked: quality == "medium", child: const Text("Medium")),
          CheckedPopupMenuItem<String>(
              value: "q:high", checked: quality == "high", child: const Text("High")),
          CheckedPopupMenuItem<String>(
              value: "q:ultra",
              checked: quality == "ultra",
              child: const Text("Ultra (needs fast Wi-Fi)")),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(enabled: false, child: Text("Picture")),
          CheckedPopupMenuItem<String>(
              value: "fit:contain",
              checked: fit == _Fit.contain,
              child: const Text("Fit (whole screen, keeps its shape)")),
          CheckedPopupMenuItem<String>(
              value: "fit:fill",
              checked: fit == _Fit.fill,
              child: const Text("Fill (no bars, crops the edges)")),
          CheckedPopupMenuItem<String>(
              value: "fit:stretch",
              checked: fit == _Fit.stretch,
              child: const Text("Stretch (fills it, changes the shape)")),
        ],
      ),
    ];
  }

  // ---------- keys and shortcuts ----------

  Widget keyButton(String label, String key) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        onPressed: () => send({"type": "key", "key": key}),
        child: Text(label),
      ),
    );
  }

  Widget hotkeyButton(String label, List<String> keys) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        onPressed: () => send({"type": "hotkey", "keys": keys}),
        child: Text(label),
      ),
    );
  }

  Widget _controlsPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textController,
                decoration: const InputDecoration(
                  hintText: "Type on laptop",
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.send),
              onPressed: () {
                final text = _textController.text;
                if (text.isNotEmpty) {
                  send({"type": "type", "text": text});
                  _textController.clear();
                }
              },
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              keyButton("Enter", "enter"),
              keyButton("Back", "backspace"),
              keyButton("Esc", "esc"),
              keyButton("Tab", "tab"),
              keyButton("←", "left"),
              keyButton("↑", "up"),
              keyButton("↓", "down"),
              keyButton("→", "right"),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              hotkeyButton("Copy", ["ctrl", "c"]),
              hotkeyButton("Paste", ["ctrl", "v"]),
              hotkeyButton("Cut", ["ctrl", "x"]),
              hotkeyButton("Select all", ["ctrl", "a"]),
              hotkeyButton("Undo", ["ctrl", "z"]),
              hotkeyButton("Alt+Tab", ["alt", "tab"]),
              hotkeyButton("Win", ["win"]),
            ],
          ),
        ),
      ],
    );
  }

  void _openKeyboardSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            // scrolls when the on-screen keyboard leaves little room (horizontal view)
            child: SingleChildScrollView(child: _controlsPanel()),
          ),
        ),
      ),
    );
  }

  // ---------- the picture ----------

  Widget _picture() {
    final frame = latestFrame;
    if (frame == null) {
      // Own background, so the text stays readable in the black horizontal view
      return ColoredBox(
        color: context.palette.background,
        child: error.isNotEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: _retry, child: const Text("Try again")),
                    ],
                  ),
                ),
              )
            : const LinkLoader(
                title: "Opening the laptop screen",
                detail: "Waiting for the first picture...",
              ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        _area = Size(c.maxWidth, c.maxHeight);
        final rect = _pictureRect(_area);

        final layer = SizedBox(
          width: c.maxWidth,
          height: c.maxHeight,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: Image.memory(
                  frame,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                ),
              ),
              Positioned(
                left: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      info,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ),
              if (viewOnly)
                Positioned(
                  right: 8,
                  top: 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.orange,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        viewOnlyLocked ? "View only (locked)" : "View only",
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        final Widget touchLayer;
        if (viewOnly) {
          touchLayer = layer; // nothing here sends anything
        } else if (dragMode) {
          touchLayer = Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: onDragDown,
            onPointerMove: onDragMove,
            onPointerUp: onDragEnd,
            onPointerCancel: onDragEnd,
            child: layer,
          );
        } else {
          touchLayer = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: onTapUp,
            onLongPressStart: onLongPress,
            onScaleUpdate: onScaleUpdate,
            child: layer,
          );
        }
        return ColoredBox(color: Colors.black, child: touchLayer);
      },
    );
  }

  // ---------- layouts ----------

  Widget _portraitBody(Widget picture) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Screen"),
        actions: _toolButtons(),
      ),
      body: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            Expanded(child: picture),
            SafeArea(
              top: false,
              child: viewOnly
                  ? const SizedBox.shrink()
                  : ConstrainedBox(
                      // with the keyboard open the panel scrolls instead of overflowing
                      constraints: BoxConstraints(maxHeight: box.maxHeight * 0.5),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: _controlsPanel(),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _landscapeBody(Widget picture) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false, // the keyboard sheet handles the keyboard itself
      body: Stack(
        children: [
          Positioned.fill(child: picture),
          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Material(
                  color: Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(28),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: _toolButtons(inOverlay: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    releaseDrag();
    _watch.dispose();
    _frameTimer?.cancel();
    _infoTimer?.cancel();
    _deviceSub?.cancel();
    screenChannel?.close();
    controlChannel?.close();
    _textController.dispose();
    // leave the phone's rotation and status bar the way they were
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Turning the phone sideways switches to the horizontal view on its own, the
    // same one the button gives, instead of squeezing the vertical layout
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (sideways != _autoLandscape) {
      _autoLandscape = sideways;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyUiMode();
      });
    }

    // the connection-lost screen goes over the picture if the laptop drops
    final picture = LinkGuard(watch: _watch, child: _picture());
    return PopScope(
      canPop: !landscape, // back leaves a locked horizontal view first
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && landscape) _setLandscape(false);
      },
      child: _wide ? _landscapeBody(picture) : _portraitBody(picture),
    );
  }
}
