/// The instrumental timer: a ring in the corner with the seconds of music left before the words come (at the start of a song, and
/// after a long break). The ring empties as they run out; it moves smoothly between the seconds it is told.
///
/// Two looks ([RingStyle]): *Stage* (the usual) is drawn like the rest of the party: the words' colour, a black outline as the
/// countdown dots have, and the number in white with a black edge as the party's numbers are; no disc behind it. *Classic* is the
/// first ring: cyan on a dark disc.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'lyric_look.dart';
import 'party_rules.dart' show RingStyle;

/// The classic ring's colour.
const instrumentalRingColor = Color(0xFF7FE3FF);

/// The colour the words are lit in with [look] (as the countdown dots are).
Color ringColourOf(LyricLook look) => look.shownColour != 0 ? Color(look.shownColour) : const Color(machinePink);

class InstrumentalRing extends StatelessWidget {
  const InstrumentalRing({super.key, required this.left, required this.of, this.size = 96, this.style = RingStyle.stage, this.colour});

  /// Seconds of music left, of [of] in all.
  final int left;
  final int of;
  final double size;
  final RingStyle style;

  /// The Stage ring's colour (null: the words' colour on this phone).
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final part = of <= 0 ? 0.0 : (left / of).clamp(0.0, 1.0);
    final classic = style == RingStyle.classic;
    Widget ring(Color c) => TweenAnimationBuilder<double>(
          // A second takes a second to go: the ring runs down evenly between the numbers.
          tween: Tween(end: part),
          duration: const Duration(seconds: 1),
          builder: (_, p, child) => CustomPaint(painter: classic ? _Ring(p) : _StageRing(p, c), child: child),
          child: Center(child: classic ? _classicNumber() : _stageNumber()),
        );
    return SizedBox(
      width: size,
      height: size,
      child: classic
          ? DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: 0.55)), child: ring(instrumentalRingColor))
          : colour != null
              ? ring(colour!)
              : ValueListenableBuilder<LyricLook>(valueListenable: LyricLook.current, builder: (_, look, _) => ring(ringColourOf(look))),
    );
  }

  Widget _classicNumber() => Text(
        '$left',
        key: const Key('instrumental-left'),
        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: size * 0.3, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
      );

  /// White with a black edge, as the party's other numbers.
  Widget _stageNumber() {
    final style = TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w900, height: 1, fontFeatures: const [FontFeature.tabularFigures()]);
    return Stack(alignment: Alignment.center, children: [
      Text('$left',
          style: style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = size * 0.07
                ..strokeJoin = StrokeJoin.round
                ..color = Colors.black)),
      Text('$left', key: const Key('instrumental-left'), style: style.copyWith(color: Colors.white)),
    ]);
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

/// A thick band in [colour] with a black edge (as the dots), over a dark track that shows what has run out.
class _StageRing extends CustomPainter {
  const _StageRing(this.part, this.colour);

  final double part;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final band = size.width * 0.11;
    final edge = size.width * 0.035;
    final box = (Offset.zero & size).deflate(band / 2 + edge);
    Paint line(double width, Color c, {bool round = false}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
      ..color = c;
    // The track: black, with a faint inside so it reads on a dark picture too.
    canvas.drawArc(box, 0, math.pi * 2, false, line(band + edge * 2, Colors.black.withValues(alpha: 0.55)));
    canvas.drawArc(box, 0, math.pi * 2, false, line(band * 0.45, Colors.white.withValues(alpha: 0.12)));
    if (part <= 0) return;
    final sweep = math.pi * 2 * part;
    canvas.drawArc(box, -math.pi / 2, sweep, false, line(band + edge * 2, Colors.black, round: true));
    canvas.drawArc(box, -math.pi / 2, sweep, false, line(band, colour, round: true));
  }

  @override
  bool shouldRepaint(_StageRing old) => old.part != part || old.colour != colour;
}
