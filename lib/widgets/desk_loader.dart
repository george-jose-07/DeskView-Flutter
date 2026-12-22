import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../core/theme/app_theme.dart';
import '../screens/dashboard/connecting_screen.dart';
import '../services/rtc_service.dart';
import 'ui.dart' show reduceMotion;

/// A loader for waiting on data: five bars rise and fall like a live meter.
/// Put it in a Center; it takes only the space it needs.
class DeskLoader extends StatelessWidget {
  final String? label;
  final double size; // height of the tallest bar
  final Color? color; // defaults to the theme's accent color
  const DeskLoader({super.key, this.label, this.size = 40, this.color});

  static const _levels = [0.5, 0.85, 1.0, 0.7, 0.4];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final still = reduceMotion(context);
    final barWidth = size / 6;

    Widget bar(int i) {
      final box = Container(
        width: barWidth,
        height: size,
        decoration: BoxDecoration(
          color: color ?? p.accent,
          borderRadius: BorderRadius.circular(barWidth / 2),
        ),
      );
      if (still) {
        return SizedBox(
          width: barWidth,
          height: size,
          child: FractionallySizedBox(
            alignment: Alignment.bottomCenter,
            heightFactor: _levels[i],
            child: box,
          ),
        );
      }
      // each bar has its own speed and start, so the row never moves in lockstep
      return box
          .animate(onPlay: (c) => c.repeat(reverse: true), delay: (i * 120).ms)
          .scaleY(
            begin: 0.25,
            end: 1,
            duration: (520 + i * 70).ms,
            curve: Curves.easeInOut,
            alignment: Alignment.bottomCenter,
          );
    }

    return Semantics(
      label: label ?? "Loading",
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < _levels.length; i++) ...[
                  if (i > 0) SizedBox(width: barWidth * 0.7),
                  bar(i),
                ],
              ],
            ),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  label!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-page loader for screens that open a channel to the laptop (View screen,
/// Shared folders). Shows the same phone-to-laptop link as the connecting
/// screen, and shows the connection's own status if the link drops meanwhile.
class LinkLoader extends StatelessWidget {
  final String title;
  final String detail;
  const LinkLoader({super.key, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rtc = RtcService.instance;
    return ListenableBuilder(
      listenable: rtc.status,
      builder: (context, _) {
        final live = rtc.connected;
        final phase = live ? LinkPhase.connecting : linkPhaseOf(rtc.status.value);
        final text = live ? detail : rtc.status.value;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(child: LinkAnimation(phase: phase)),
                const SizedBox(height: 28),
                Semantics(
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
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
