import 'dart:ui';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';

/// A card that turns see-through and blurs what is behind it when frosted glass is on.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final Clip? clipBehavior;
  const GlassCard({super.key, required this.child, this.margin, this.clipBehavior});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!ThemeController.glass.value) {
      return Card(margin: margin, clipBehavior: clipBehavior, child: child);
    }
    final dark = p.brightness == Brightness.dark;
    final radius = BorderRadius.circular(18);
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.panel.withValues(alpha: dark ? 0.55 : 0.60),
              borderRadius: radius,
              border: Border.all(color: dark ? const Color(0x2EFFFFFF) : Color.lerp(p.line, Colors.white, 0.35)!),
            ),
            // a faint sheen from the top left, like light catching the glass
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(dark ? 0x17FFFFFF : 0x73FFFFFF), const Color(0x00FFFFFF)],
                  stops: const [0, 0.6],
                ),
              ),
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Page background with soft pools of colour, so the glass has something to blur.
class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final a = !ThemeController.glass.value ? 0.0 : (p.brightness == Brightness.dark ? 0.34 : 0.30);
    Widget glow(Alignment at, double radius, Color c) => Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: at, radius: radius, colors: [c, c.withValues(alpha: 0)]),
            ),
          ),
        );
    return ColoredBox(
      color: p.background,
      child: Stack(fit: StackFit.expand, children: [
        glow(const Alignment(-0.9, -0.85), 0.95, p.accent.withValues(alpha: a)),
        glow(const Alignment(1.0, -0.25), 0.8, Color.lerp(p.accent, p.series1, 0.55)!.withValues(alpha: a * 0.7)),
        glow(const Alignment(0.25, 1.05), 0.95, p.accent.withValues(alpha: a * 0.8)),
        child,
      ]),
    );
  }
}
