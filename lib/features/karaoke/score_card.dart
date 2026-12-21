/// The score after a song: the number counts up from 00 to the score, then the verdict shows and, for a good score, confetti falls.
/// One animation controller drives it all; the confetti is a few dozen small shapes drawn by one painter (nothing is kept per frame).
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'party_rules.dart';
import 'party_texts.dart';

const _pink = Color(0xFFFF2D95);
const _confettiColors = [Color(0xFFFF2D95), Color(0xFFFFC107), Color(0xFF29B6F6), Color(0xFF66BB6A), Color(0xFFAB47BC), Colors.white];

class PartyScoreCard extends StatefulWidget {
  const PartyScoreCard({
    super.key,
    required this.result,
    required this.onTap,
    this.hint,
    this.countFor = const Duration(milliseconds: 2400),
    this.random,
    this.confetti = 70,
    this.confettiFor = const Duration(milliseconds: 3600),
    this.confettiAlways = false,
    this.longestStep,
    this.onDone,
    this.style = ScoreStyle.countUp,
  });

  /// The digits spin and stop one by one (as on a karaoke machine), or the number counts up.
  final ScoreStyle style;

  /// The most the card moves on from one drawn picture to the next (null: as the clock goes). A TV box that stops drawing for a
  /// few seconds as the song ends would otherwise show the number already counted and the confetti almost over: with this, the
  /// count waits for it.
  final Duration? longestStep;

  /// When it has all been shown, with the longest pause between two pictures (a TV logs it).
  final void Function(Duration longestPause)? onDone;

  /// How many pieces of confetti fall (0: none), for how long, and whether for every score (not only from [goodScoreFrom]).
  final int confetti;
  final Duration confettiFor;
  final bool confettiAlways;

  final SongResult result;
  final VoidCallback onTap;

  /// What to do next (empty on a TV, which has no touch).
  /// (The usual: Tap to go on; empty: none.)
  final String? hint;

  /// How long the number takes to count up.
  final Duration countFor;
  final Random? random;

  @override
  State<PartyScoreCard> createState() => _PartyScoreCardState();
}

class _PartyScoreCardState extends State<PartyScoreCard> with SingleTickerProviderStateMixin {
  // The count takes the first part of the time, the confetti the rest.
  final _t = ValueNotifier<double>(0);
  late final _ticker = createTicker(_tick);
  late final Duration _total;
  Duration _last = Duration.zero;
  Duration _shown = Duration.zero;
  Duration _longestPause = Duration.zero;
  late final List<_Piece> _pieces;
  late final double _countShare;

  @override
  void initState() {
    super.initState();
    final random = widget.random ?? Random();
    _pieces = [for (var i = 0; i < widget.confetti; i++) _Piece(random)];
    final total = widget.countFor + widget.confettiFor;
    _countShare = widget.countFor.inMilliseconds / total.inMilliseconds;
    _total = total;
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  /// The score's digits [count] of the way through: each spins until its turn to stop, from the left, the last at the end.
  String _rolled(int score, double count) {
    final digits = score.toString().padLeft(2, '0');
    final n = digits.length;
    // About 18 changes a second; each digit at its own place in the turn, so they do not all show the same.
    final step = _shown.inMilliseconds ~/ 55;
    return String.fromCharCodes([
      for (var i = 0; i < n; i++)
        // Digit i stops at its turn: of two, the first at 78% of the time and the last at the end.
        count >= 0.55 + 0.45 * (i + 1) / n ? digits.codeUnitAt(i) : 48 + _scramble(step, i),
    ]);
  }

  /// A digit that looks random for each [step] and place, and the same every time it is drawn at that step.
  static int _scramble(int step, int place) {
    var x = (step * 0x9E3779B1 + place * 0x85EBCA77) & 0xFFFFFFFF;
    x = ((x ^ (x >> 15)) * 0x2C1B3C6D) & 0xFFFFFFFF;
    return (x ^ (x >> 12)) % 10;
  }

  void _tick(Duration elapsed) {
    final pause = elapsed - _last;
    _last = elapsed;
    if (pause > _longestPause) _longestPause = pause;
    final most = widget.longestStep;
    _shown += most != null && pause > most ? most : pause;
    final t = _total.inMicroseconds <= 0 ? 1.0 : (_shown.inMicroseconds / _total.inMicroseconds).clamp(0.0, 1.0);
    _t.value = t;
    if (t >= 1) {
      _ticker.stop();
      widget.onDone?.call(_longestPause);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final tier = r.tier;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final t = still ? 1.0 : _t.value;
        final count = (t / _countShare).clamp(0.0, 1.0);
        final shown = widget.style == ScoreStyle.rolling ? _rolled(r.score, count) : (r.score * Curves.easeOutCubic.transform(count)).round().toString().padLeft(2, '0');
        final done = count >= 1;
        // After the count, the confetti falls over the whole stage.
        final rain = done && _pieces.isNotEmpty && (widget.confettiAlways || r.score >= goodScoreFrom) && !still ? ((t - _countShare) / (1 - _countShare)).clamp(0.0, 1.0) : -1.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (rain >= 0 && rain < 1) IgnorePointer(child: CustomPaint(key: const Key('party-confetti'), painter: _ConfettiPainter(_pieces, rain * widget.confettiFor.inMilliseconds, widget.confettiFor.inMilliseconds))),
            Center(
              child: GestureDetector(
                key: const Key('party-result'),
                onTap: widget.onTap,
                child: _badged(r.badge, t, still, Container(
                  padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
                  decoration: BoxDecoration(color: const Color(0xDD14141A), borderRadius: BorderRadius.circular(28), border: Border.all(color: _pink, width: 3)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The verdict shows when the count ends (the space is kept so the card does not change size).
                      Opacity(
                        opacity: done ? 1 : 0,
                        child: Text(tier.title, key: const Key('party-tier'), style: const TextStyle(color: _pink, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 3)),
                      ),
                      Text(
                        shown,
                        key: const Key('party-score'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 84,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          shadows: done ? const [Shadow(color: _pink, blurRadius: 18)] : null,
                        ),
                      ),
                      Opacity(opacity: done ? 1 : 0, child: Text(tier.line, style: const TextStyle(color: Colors.white70, fontSize: 18))),
                      const SizedBox(height: 6),
                      Text(
                        r.auto ? r.singer : partyText(r.votes == 1 ? 'score_votes_one' : 'score_votes', {'singer': r.singer, 'votes': r.votes}),
                        key: const Key('party-score-by'),
                        style: const TextStyle(color: Colors.white54, fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      if ((widget.hint ?? partyText('score_hint')).isNotEmpty) Text(widget.hint ?? partyText('score_hint'), style: const TextStyle(color: Colors.white38, fontSize: 12)),
                    ],
                  ),
                )),
              ),
            ),
          ],
        );
      },
    );
  }

  /// [card] with a gold ribbon on its top edge, which pops up when the number has counted up.
  Widget _badged(String? badge, double t, bool still, Widget card) {
    if (badge == null) return card;
    final pop = still ? 1.0 : Curves.elasticOut.transform(((t - _countShare) / 0.2).clamp(0.0, 1.0));
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        card,
        Positioned(
          top: -24,
          child: Transform.rotate(
            angle: -0.04,
            child: Transform.scale(
              scale: pop,
              child: Container(
                key: const Key('party-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFFFFC107), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3))]),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.star_rounded, color: Color(0xFF5A1030), size: 24),
                    const SizedBox(width: 6),
                    Text(badge, style: const TextStyle(color: Color(0xFF5A1030), fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One piece of confetti: where it starts across the top, how fast it falls, sways and turns.
class _Piece {
  _Piece(Random r)
      : x = r.nextDouble(),
        delay = r.nextDouble(),
        speed = 0.7 + r.nextDouble() * 0.6,
        sway = 0.02 + r.nextDouble() * 0.05,
        phase = r.nextDouble() * pi * 2,
        spin = 2 + r.nextDouble() * 6,
        size = 6 + r.nextDouble() * 8,
        color = _confettiColors[r.nextInt(_confettiColors.length)];

  final double x, delay, speed, sway, phase, spin, size;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.pieces, this.ms, this.lengthMs);

  final List<_Piece> pieces;

  /// How long it has been falling, of how long it falls in all (ms).
  final double ms;
  final int lengthMs;

  /// How long one piece takes from the top to the bottom at its usual speed.
  static const _fallMs = 2600.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in pieces) {
      // Each piece takes about the same time to fall; a long rain sends them off one after another all along it.
      // (Every piece is down by the end: in a short rain they fall faster.)
      final fall = min(_fallMs / p.speed, lengthMs * 0.9);
      final start = p.delay * (lengthMs - fall);
      final u = ((ms - start) / fall).clamp(0.0, 1.0);
      if (u <= 0 || u >= 1) continue;
      final y = -20 + (size.height + 40) * u;
      final x = size.width * (p.x + sin(u * 6 + p.phase) * p.sway);
      paint.color = p.color.withValues(alpha: u > 0.85 ? (1 - u) / 0.15 : 1);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(u * p.spin)
        ..drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.5), paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.ms != ms;
}
