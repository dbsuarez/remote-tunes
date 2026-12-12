/// The instrumental timer: a ring in the corner with the seconds of music left before the words come (at the start of a song, and
/// after a long break). The ring empties as they run out; it moves smoothly between the seconds it is told.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The ring's colour (as the line of the words it waits for).
const instrumentalRingColor = Color(0xFF7FE3FF);

class InstrumentalRing extends StatelessWidget {
  const InstrumentalRing({super.key, required this.left, required this.of, this.size = 96});

  /// Seconds of music left, of [of] in all.
  final int left;
  final int of;
  final double size;

  @override
  Widget build(BuildContext context) {
    final part = of <= 0 ? 0.0 : (left / of).clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: 0.55)),
        child: TweenAnimationBuilder<double>(
          // A second takes a second to go: the ring runs down evenly between the numbers.
          tween: Tween(end: part),
          duration: const Duration(seconds: 1),
          builder: (_, p, child) => CustomPaint(painter: _Ring(p), child: child),
          child: Center(
            child: Text(
              '$left',
              key: const Key('instrumental-left'),
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: size * 0.3, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.part);

  final double part;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.08;
    final rect = Offset.zero & size;
    final box = rect.deflate(stroke * 1.6);
    canvas.drawArc(box, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: 0.15));
    if (part <= 0) return;
    canvas.drawArc(box, -math.pi / 2, math.pi * 2 * part, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = instrumentalRingColor);
  }

  @override
  bool shouldRepaint(_Ring old) => old.part != part;
}
