import 'dart:async';
import 'package:deskview/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'ui.dart';

/// Where the first connection to a laptop currently stands
enum LinkPhase { connecting, retrying, reading, failed }

/// Works out the phase from the text RtcService puts in `status`
LinkPhase linkPhaseOf(String status) {
  if (status == "Connected") return LinkPhase.reading;
  if (status.startsWith("Error") || status.contains("Tap Reconnect")) {
    return LinkPhase.failed;
  }
  if (status.contains("retrying")) return LinkPhase.retrying;
  return LinkPhase.connecting;
}

/// Shown instead of the dashboard until the first reading arrives.
/// A dot travels from the phone to the laptop while connecting; the line
/// fills in when connected and breaks when the laptop can't be reached.
class ConnectingView extends StatefulWidget {
  final String deviceName;
  final String status;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const ConnectingView({
    super.key,
    required this.deviceName,
    required this.status,
    required this.onRetry,
    required this.onBack,
  });

  @override
  State<ConnectingView> createState() => _ConnectingViewState();
}

class _ConnectingViewState extends State<ConnectingView> {
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final phase = linkPhaseOf(widget.status);
    final name = widget.deviceName;

    final (title, detail) = switch (phase) {
      LinkPhase.connecting => (
        "Connecting to $name",
        "Reaching your laptop. This usually takes a few seconds.",
      ),
      LinkPhase.retrying => ("Still trying to reach $name", widget.status),
      LinkPhase.reading => ("Connected to $name", "Reading system data..."),
      LinkPhase.failed => (
        "Couldn't reach $name",
        "Check that the laptop is on and DeskView is running, then try again.",
      ),
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: LinkAnimation(phase: phase)),
              const SizedBox(height: 28),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Semantics(
                  key: ValueKey(phase),
                  liveRegion: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        detail,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.muted),
                      ),
                      if (phase == LinkPhase.failed && widget.status.startsWith("Error")) ...[
                        const SizedBox(height: 8),
                        Text(
                          widget.status,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: p.muted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_slow && phase == LinkPhase.connecting)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    "Taking longer than usual. Make sure DeskView is running on the laptop.",
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: p.warn),
                  ).animate().fadeIn(duration: 400.ms),
                ),
              if (phase == LinkPhase.failed) ...[
                const SizedBox(height: 24),
                ...[
                  FilledButton(onPressed: widget.onRetry, child: const Text("Try again")),
                  TextButton(onPressed: widget.onBack, child: const Text("Back to devices")),
                ].animate(interval: 80.ms).fadeIn(duration: 250.ms).slideY(
                      begin: 0.2,
                      end: 0,
                      curve: Curves.easeOut,
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class LinkAnimation extends StatelessWidget {
  final LinkPhase phase;
  const LinkAnimation({required this.phase});

  static const double _span = 128; // length of the line between the two icons
  static const double _dot = 8;

  Widget _node(AppPalette p, IconData icon, Color color) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(
      color: p.panel,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.55)),
    ),
    child: Icon(icon, color: color),
  );

  Widget _line(BuildContext context, AppPalette p) {
    final still = reduceMotion(context);
    switch (phase) {
      case LinkPhase.failed:
        // a broken line: two stubs with a gap between them
        final stub = Expanded(
          child: Container(height: 2, color: p.bad.withValues(alpha: 0.5)),
        );
        return Row(children: [stub, const SizedBox(width: 40), stub]);

      case LinkPhase.reading:
        final line = Container(height: 2, color: p.good);
        return still
            ? line
            : line.animate().scaleX(
                  begin: 0,
                  end: 1,
                  alignment: Alignment.centerLeft,
                  duration: 450.ms,
                  curve: Curves.easeOut,
                );

      case LinkPhase.connecting:
      case LinkPhase.retrying:
        final dot = Container(
          width: _dot,
          height: _dot,
          decoration: BoxDecoration(
            color: phase == LinkPhase.retrying ? p.warn : p.accent,
            shape: BoxShape.circle,
          ),
        );
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(height: 2, color: p.line),
            if (still)
              Align(child: dot)
            else
              dot
                  .animate(onPlay: (c) => c.repeat())
                  .fadeIn(duration: 200.ms)
                  .moveX(
                    begin: 0,
                    end: _span - _dot,
                    duration: 1200.ms,
                    curve: Curves.easeInOut,
                  )
                  .fadeOut(delay: 1000.ms, duration: 200.ms),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final failed = phase == LinkPhase.failed;
    final done = phase == LinkPhase.reading;
    final color = failed ? p.bad : (done ? p.good : p.accent);

    Widget laptop = _node(p, Icons.laptop, color);
    if (done && !reduceMotion(context)) {
      laptop = laptop.animate().scaleXY(
            begin: 0.88,
            end: 1,
            duration: 350.ms,
            curve: Curves.easeOutBack,
          );
    }

    Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _node(p, Icons.phone_android, color),
        SizedBox(width: _span, child: _line(context, p)),
        laptop,
      ],
    );
    if (failed && !reduceMotion(context)) {
      row = row.animate().shakeX(amount: 3, hz: 4, duration: 400.ms);
    }
    return row;
  }
}
