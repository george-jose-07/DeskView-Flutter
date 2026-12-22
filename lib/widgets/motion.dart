import 'dart:async';
import 'dart:io';
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import 'glass.dart';
import 'logo.dart';

/// Fade and slide used by every MaterialPageRoute.
class SmoothTransitions extends PageTransitionsBuilder {
  const SmoothTransitions();
  @override
  Widget buildTransitions<T>(route, context, animation, secondary, child) {
    final a = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(a),
        child: child,
      ),
    );
  }
}

/// Puts the glass backdrop behind each page, then applies its transition.
class GlassPages extends PageTransitionsBuilder {
  final PageTransitionsBuilder base;
  const GlassPages(this.base);
  @override
  Widget buildTransitions<T>(route, context, animation, secondary, child) =>
      base.buildTransitions<T>(route, context, animation, secondary, GlassBackdrop(child: child));
}

/// A number that counts to each new value.
class CountUp extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  const CountUp(this.value, this.format, {super.key, this.style});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text(format(v), style: style),
      );
}

/// Shrinks a little while touched. Does not take over the child's taps.
class PressScale extends StatefulWidget {
  final Widget child;
  const PressScale({super.key, required this.child});
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool down = false;
  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => setState(() => down = true),
        onPointerUp: (_) => setState(() => down = false),
        onPointerCancel: (_) => setState(() => down = false),
        child: AnimatedScale(
          scale: down ? 0.97 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// An icon button whose icon turns once when tapped.
class SpinIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const SpinIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});
  @override
  State<SpinIconButton> createState() => _SpinIconButtonState();
}

class _SpinIconButtonState extends State<SpinIconButton> {
  double turns = 0;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: widget.tooltip,
        icon: AnimatedRotation(
          turns: turns,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOutCubic,
          child: Icon(widget.icon),
        ),
        onPressed: () {
          setState(() => turns++);
          widget.onPressed();
        },
      );
}

/// Must be held until the fill completes.
class HoldButton extends StatefulWidget {
  final String label;
  final VoidCallback onDone;
  const HoldButton({super.key, required this.label, required this.onDone});
  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _release([_]) {
    if (!c.isCompleted) c.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final bad = context.palette.bad;
    return Semantics(
      button: true,
      onLongPress: widget.onDone,
      child: GestureDetector(
        onTapDown: (_) => c.forward(),
        onTapUp: _release,
        onTapCancel: _release,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: bad),
              gradient: LinearGradient(
                colors: [bad.withValues(alpha: 0.4), Colors.transparent],
                stops: [c.value, c.value],
              ),
            ),
            child: Text(widget.label),
          ),
        ),
      ),
    );
  }
}

/// Covers the app with an offline page; the screens underneath keep their state.
class OfflineGate extends StatefulWidget {
  final Widget child;
  const OfflineGate({super.key, required this.child});
  @override
  State<OfflineGate> createState() => _OfflineGateState();
}

class _OfflineGateState extends State<OfflineGate> {
  Timer? timer;
  bool offline = false, checking = false;
  int fails = 0, spins = 0;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => _check());
    _check();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (checking) return;
    checking = true;
    try {
      final s = await Socket.connect('firestore.googleapis.com', 443, timeout: const Duration(seconds: 4));
      s.destroy();
      fails = 0;
    } catch (_) {
      fails++;
    }
    checking = false;
    // two misses in a row, so one slow check doesn't flash the page
    if (mounted) setState(() => offline = fails >= 2);
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: !offline
              ? const SizedBox.shrink()
              : Scaffold(
                  backgroundColor: context.palette.background,
                  body: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.cloud_off_outlined, size: 56, color: context.palette.bad),
                      const SizedBox(height: 16),
                      const Text("You're offline", style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      const Text("Check your internet connection."),
                      const SizedBox(height: 20),
                      PressScale(
                        child: FilledButton.icon(
                          onPressed: () {
                            setState(() => spins++);
                            _check();
                          },
                          icon: AnimatedRotation(
                            turns: spins.toDouble(),
                            duration: const Duration(milliseconds: 700),
                            curve: Curves.easeInOutCubic,
                            child: const Icon(Icons.refresh),
                          ),
                          label: const Text('Retry'),
                        ),
                      ),
                    ]),
                  ),
                ),
        ),
      ]);
}

/// Flies the logo from the splash position to the app bar's top left.
class LaunchFlight extends StatefulWidget {
  final Widget child;
  const LaunchFlight({super.key, required this.child});
  @override
  State<LaunchFlight> createState() => _LaunchFlightState();
}

class _LaunchFlightState extends State<LaunchFlight> {
  bool done = false;
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final from = Rect.fromCenter(center: mq.size.center(Offset.zero), width: 84, height: 84);
    final to = Rect.fromLTWH(16, mq.padding.top + (kToolbarHeight - 32) / 2, 32, 32);
    return Stack(children: [
      widget.child,
      if (!done && !mq.disableAnimations)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 850),
          curve: Curves.easeInOutCubic,
          onEnd: () => setState(() => done = true),
          builder: (context, t, _) {
            final r = Rect.lerp(from, to, t)!;
            return IgnorePointer(
              child: Stack(children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: context.palette.background.withValues(alpha: lerpDouble(1, 0, t)!),
                  ),
                ),
                Positioned.fromRect(rect: r, child: DeskViewLogo(size: r.width)),
              ]),
            );
          },
        ),
    ]);
  }
}
