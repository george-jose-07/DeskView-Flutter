import 'package:flutter/material.dart';

/// The DeskView icon (a bold "D" whose counter is a screen, with a pointer dot),
/// drawn in code so it stays sharp at any size and needs no image file.
///
/// It takes its colours from the current theme: the tile uses the theme's accent
/// and the mark uses its background colour, so the logo always has strong contrast
/// and matches whichever palette is chosen. Pass [tile] or [mark] to override.
class DeskViewLogo extends StatelessWidget {
  final double size;
  final Color? tile;
  final Color? mark;
  const DeskViewLogo({super.key, this.size = 40, this.tile, this.mark});

  @override
  Widget build(BuildContext context) {
    // colorScheme.primary is the palette's accent, onPrimary is its background
    // (see themeFor), so this follows every theme without importing the palette.
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: "DeskView",
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _LogoPainter(
              tile: tile ?? colors.primary,
              mark: mark ?? colors.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  final Color tile;
  final Color mark;
  const _LogoPainter({required this.tile, required this.mark});

  @override
  void paint(Canvas canvas, Size size) {
    // everything below is drawn on a 1024 x 1024 grid, then scaled to fit
    canvas.save();
    canvas.scale(size.width / 1024, size.height / 1024);

    // the rounded tile
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 1024, 1024),
        const Radius.circular(230),
      ),
      Paint()..color = tile,
    );

    // enlarge the mark by 1.25 around the centre of the tile
    canvas.translate(512, 512);
    canvas.scale(1.25);
    canvas.translate(-512, -512);

    // the D, with the screen cut out of it (even-odd fill makes the hole)
    final d = Path()
      ..fillType = PathFillType.evenOdd
    // outer shape: rounded left corners, semicircle on the right
      ..moveTo(310, 252)
      ..lineTo(502, 252)
      ..arcToPoint(
        const Offset(502, 772),
        radius: const Radius.circular(260),
        clockwise: true,
      )
      ..lineTo(310, 772)
      ..quadraticBezierTo(262, 772, 262, 724)
      ..lineTo(262, 300)
      ..quadraticBezierTo(262, 252, 310, 252)
      ..close()
    // the screen (counter)
      ..moveTo(372, 382)
      ..lineTo(590, 382)
      ..quadraticBezierTo(650, 382, 650, 442)
      ..lineTo(650, 582)
      ..quadraticBezierTo(650, 642, 590, 642)
      ..lineTo(432, 642)
      ..quadraticBezierTo(372, 642, 372, 582)
      ..lineTo(372, 442)
      ..quadraticBezierTo(372, 382, 432, 382)
      ..close();

    final paint = Paint()
      ..color = mark
      ..isAntiAlias = true;

    canvas.drawPath(d, paint);

    // the pointer dot inside the screen
    canvas.drawCircle(const Offset(574, 566), 40, paint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.tile != tile || old.mark != mark;
}