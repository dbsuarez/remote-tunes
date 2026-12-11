/// A line of words that changes colour from left to right as it is sung, and the clock that moves the colour on every frame.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// The position of the song, in ms, on every frame: the player reports it only some ten times a second, so in between it is
/// moved along, and small differences are evened out rather than jumped over. It rests when no reports come.
class LyricClock extends ValueNotifier<double> {
  LyricClock(TickerProvider vsync, ValueListenable<int> position)
      : _position = position,
        super(position.value.toDouble()) {
    _ticker = vsync.createTicker(_tick);
    position.addListener(_report);
  }

  /// A difference larger than this is a jump in the song.
  static const jump = 400;

  /// Without a report for this long, the song is taken to be paused.
  static const _quiet = 250;

  ValueListenable<int> _position;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _since = 0;

  /// Goes on with another player's position (the clock itself stays: lines on their way out still look at it).
  void follow(ValueListenable<int> position) {
    _position.removeListener(_report);
    _position = position..addListener(_report);
    _report();
  }

  void _report() {
    _since = 0;
    final now = _position.value.toDouble();
    if ((now - value).abs() > jump) value = now;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1000;
    _last = elapsed;
    _since += dt;
    if (_since > _quiet) {
      _ticker.stop();
      return;
    }
    final moved = value + dt;
    final off = _position.value + _since - moved;
    // Never back: a letter that is coloured stays so.
    value = math.max(value, moved + off * (1 - math.exp(-dt / 200)));
  }

  @override
  void dispose() {
    _position.removeListener(_report);
    _ticker.dispose();
    super.dispose();
  }
}

/// A piece of a line, sung from [fromMs] to [toMs] (the same: it is lit at once).
typedef SungPiece = ({String text, double fromMs, double toMs});

/// When each piece of a line is sung: until the next one, but not longer than a held note (the colour does not creep through a
/// pause). [endMs] is when the next line starts. A line that is timed only as a whole is lit at once: nothing says how it goes.
List<SungPiece> sungPieces(List<({int ms, String text})> words, int? endMs) {
  if (words.length == 1 && words.first.text.trim().contains(' ')) {
    return [(text: words.first.text, fromMs: words.first.ms.toDouble(), toMs: words.first.ms.toDouble())];
  }
  return [
    for (var i = 0; i < words.length; i++)
      () {
        final from = words[i].ms;
        final last = i + 1 == words.length;
        final most = last ? (words[i].text.trim().length * 90).clamp(250, 1000) : 1500;
        final next = last ? endMs : words[i + 1].ms;
        final to = next == null ? from + most : math.min(next, from + most);
        return (text: words[i].text, fromMs: from.toDouble(), toMs: math.max(from, to).toDouble());
      }(),
  ];
}

/// The colours of the letters and of their edge.
typedef LetterColours = ({Color fill, Color edge});

class SungText extends StatelessWidget {
  const SungText({super.key, required this.pieces, required this.clock, required this.style, required this.sung, required this.unsung, required this.edgeWidth, this.shrink = false, this.shadow = false});

  final List<SungPiece> pieces;
  final ValueListenable<num> clock;
  final TextStyle style;
  final LetterColours sung;
  final LetterColours unsung;
  final double edgeWidth;

  /// A soft shadow behind the letters.
  final bool shadow;

  /// A line too long for one row is made smaller (to 60%) before it goes on to a second one.
  final bool shrink;

  @override
  Widget build(BuildContext context) {
    final text = pieces.map((p) => p.text).join();
    var base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(textAlign: TextAlign.center, textDirection: direction, textScaler: scaler);
        void measure(double width) => painter
          ..text = TextSpan(text: text, style: base)
          ..layout(maxWidth: width);
        final room = math.max(1.0, box.maxWidth - edgeWidth * 2);
        var edge = edgeWidth;
        measure(double.infinity);
        if (shrink && painter.width > room) {
          final scale = math.max(0.6, room / painter.width * 0.99);
          base = base.copyWith(fontSize: base.fontSize! * scale);
          edge *= scale;
          measure(double.infinity);
        }
        if (painter.width > room) measure(room);
        // As wide as its longest row, so what is around it fits it.
        final width = math.min(room, painter.computeLineMetrics().fold(0.0, (w, m) => math.max(w, m.width)).ceilToDouble() + 1);
        painter.layout(minWidth: width, maxWidth: width);
        final rows = <({double top, double bottom})>[];
        for (final m in painter.computeLineMetrics()) {
          final top = m.baseline - m.ascent;
          rows.add((top: top, bottom: top + m.height));
        }
        final boxes = <({SungPiece piece, List<({Rect rect, int row})> parts})>[];
        var at = 0;
        for (final p in pieces) {
          final from = math.min(at, text.length);
          final to = math.min(at += p.text.length, text.length);
          final parts = <({Rect rect, int row})>[];
          if (to > from) {
            for (final b in painter.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))) {
              final r = b.toRect();
              final row = rows.indexWhere((l) => r.center.dy < l.bottom);
              parts.add((rect: r, row: row < 0 ? rows.length - 1 : row));
            }
          }
          boxes.add((piece: p, parts: parts));
        }
        painter.dispose();

        final soft = base.fontSize! * 0.1;
        final shadows = shadow ? [Shadow(color: Colors.black87, blurRadius: soft, offset: Offset(soft * 0.6, soft * 0.6))] : null;
        // How far the edge and the shadow reach outside the letters' own space.
        final reach = edge + (shadow ? soft * 2.5 : 0);
        Widget letters(LetterColours c) => Stack(
              children: [
                for (final edgePass in [if (edge > 0) true, false])
                  SizedBox(
                    width: width,
                    child: Text.rich(
                      TextSpan(
                        text: text,
                        style: edgePass
                            ? base.copyWith(
                                shadows: shadows,
                                foreground: Paint()
                                  ..style = PaintingStyle.stroke
                                  ..strokeWidth = edge
                                  ..strokeJoin = StrokeJoin.round
                                  ..color = c.edge)
                            : base.copyWith(color: c.fill, shadows: edge > 0 ? null : shadows),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            );
        return RepaintBoundary(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ClipPath(clipper: _SungClip(boxes, rows, clock, reach, rest: true), child: letters(unsung)),
              ExcludeSemantics(child: ClipPath(clipper: _SungClip(boxes, rows, clock, reach, rest: false), child: letters(sung))),
            ],
          ),
        );
      },
    );
  }
}

/// How far the colour has come in each row of the line: from the left edge, in pixels (minus infinity: not begun).
List<double> sungEdges(List<({SungPiece piece, List<({Rect rect, int row})> parts})> boxes, int rows, double ms) {
  final to = List.filled(rows, double.negativeInfinity);
  for (final b in boxes) {
    final p = b.piece;
    if (ms < p.fromMs) break;
    final done = p.toMs <= p.fromMs ? 1.0 : ((ms - p.fromMs) / (p.toMs - p.fromMs)).clamp(0.0, 1.0);
    // A piece that goes on in the next row: its letters in order.
    var left = done * b.parts.fold(0.0, (w, x) => w + x.rect.width);
    for (final x in b.parts) {
      if (left <= 0) break;
      to[x.row] = math.max(to[x.row], x.rect.left + math.min(left, x.rect.width));
      left -= x.rect.width;
    }
  }
  // The last piece is done: so is the edge of its last letter.
  if (boxes.isNotEmpty && ms >= boxes.last.piece.toMs && ms >= boxes.last.piece.fromMs) to.fillRange(0, rows, double.infinity);
  // A row that has been left behind is done to its end.
  for (var r = 0; r + 1 < rows; r++) {
    if (to.skip(r + 1).any((x) => x.isFinite)) to[r] = double.infinity;
  }
  return to;
}

class _SungClip extends CustomClipper<Path> {
  _SungClip(this.boxes, this.rows, this.clock, this.edge, {required this.rest}) : super(reclip: clock);

  final List<({SungPiece piece, List<({Rect rect, int row})> parts})> boxes;
  final List<({double top, double bottom})> rows;
  final ValueListenable<num> clock;
  final double edge;

  /// The part not sung yet.
  final bool rest;

  @override
  Path getClip(Size size) {
    final to = sungEdges(boxes, rows.length, clock.value.toDouble());
    final path = Path();
    for (var r = 0; r < rows.length; r++) {
      final top = r == 0 ? -edge : rows[r].top;
      final bottom = r + 1 == rows.length ? size.height + edge : rows[r].bottom;
      final x = to[r].clamp(-edge, size.width + edge);
      final rect = rest ? Rect.fromLTRB(x, top, size.width + edge, bottom) : Rect.fromLTRB(-edge, top, x, bottom);
      if (!rect.isEmpty) path.addRect(rect);
    }
    return path;
  }

  @override
  bool shouldReclip(_SungClip old) => true;
}
