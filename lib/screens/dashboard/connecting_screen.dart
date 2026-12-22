import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/ui.dart';

/// Where the connection to a laptop currently stands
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

/// Turns an error into a sentence that can be shown to the person.
String describeError(Object e) {
  if (e is TimeoutException) {
    return "The laptop didn't answer in time. Check that it is on, online and "
        "running DeskView.";
  }
  var text = e.toString();
  for (final prefix in const ["Exception: ", "Error: "]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  return text;
}

/// Shown instead of the dashboard until the first reading arrives, and (with
/// [lost] set) on top of it when a working connection drops, for example
/// because the laptop was switched off or DeskView was closed there.
/// A dot travels from the phone to the laptop while connecting; the line
/// fills in when connected and breaks when the laptop can't be reached.
class ConnectingView extends StatefulWidget {
  final String deviceName;
  final String status;
  final bool lost;
  final bool timedOut; // the connection did not come up in time
  final String? errorText; // an error from starting the connection
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const ConnectingView({
    super.key,
    required this.deviceName,
    required this.status,
    required this.onRetry,
    required this.onBack,
    this.lost = false,
    this.timedOut = false,
    this.errorText,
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
    final lost = widget.lost;
    final name = widget.deviceName;

    // "Connection unstable" is not shown as text: once it has lasted long
    // enough to matter it counts as a lost connection that is being retried.
    final phase = (widget.timedOut || widget.errorText != null)
        ? LinkPhase.failed
        : (lost && widget.status.contains("unstable"))
            ? LinkPhase.retrying
            : linkPhaseOf(widget.status);

    final (title, detail) = switch (phase) {
      LinkPhase.connecting => lost
          ? ("Reconnecting to $name", "Trying to reach your laptop again.")
          : (
              "Connecting to $name",
              "Reaching your laptop. This usually takes a few seconds.",
            ),
      LinkPhase.retrying => lost
          ? (
              "Lost connection to $name",
              "The laptop may have turned off, gone to sleep, or closed DeskView.",
            )
          : ("Still trying to reach $name", widget.status),
      LinkPhase.reading => ("Connected to $name", "Reading system data..."),
      LinkPhase.failed => widget.timedOut
          ? (
              "Connection timed out",
              "$name didn't answer. Make sure the laptop is on, connected to the "
                  "internet and running DeskView, then try again.",
            )
          : widget.errorText != null
              ? (
                  "Couldn't connect to $name",
                  "Something went wrong while connecting.",
                )
              : lost
                  ? (
                      "$name is offline",
                      "Turn the laptop on and make sure DeskView is running, then reconnect.",
                    )
                  : (
                      "Couldn't reach $name",
                      "Check that the laptop is on and DeskView is running, then try again.",
                    ),
    };

    // one more small line: the raw error, or the countdown to the next retry
    final String? statusExtra =
        (phase == LinkPhase.failed && widget.status.startsWith("Error"))
            ? widget.status
            : (lost && phase == LinkPhase.retrying && widget.status.contains("retrying"))
                ? widget.status
                : null;
    final String? extra = widget.errorText ?? statusExtra;

    final canRetry =
        phase == LinkPhase.failed || (lost && phase == LinkPhase.retrying);
    final showButtons = canRetry || lost;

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
                      if (extra != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          extra,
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
              if (showButtons) ...[
                const SizedBox(height: 24),
                ...[
                  if (canRetry)
                    FilledButton(
                      onPressed: widget.onRetry,
                      child: Text(lost ? "Reconnect" : "Try again"),
                    ),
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
  const LinkAnimation({super.key, required this.phase});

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
