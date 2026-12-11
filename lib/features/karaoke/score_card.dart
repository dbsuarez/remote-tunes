/// The score after a song: the number counts up from 00 to the score, then the verdict shows and, for a good score, confetti falls.
/// One animation controller drives it all; the confetti is a few dozen small shapes drawn by one painter (nothing is kept per frame).
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'party_rules.dart';

const _pink = Color(0xFFFF2D95);
const _confettiColors = [Color(0xFFFF2D95), Color(0xFFFFC107), Color(0xFF29B6F6), Color(0xFF66BB6A), Color(0xFFAB47BC), Colors.white];

/// Confetti starts at this score (NICE ONE and up).
const confettiFrom = 70;

class PartyScoreCard extends StatefulWidget {
  const PartyScoreCard({super.key, required this.result, required this.onTap, this.hint = 'Tap to go on', this.countFor = const Duration(milliseconds: 2400), this.random});

  final SongResult result;
  final VoidCallback onTap;

  /// What to do next (empty on a TV, which has no touch).
  final String hint;

  /// How long the number takes to count up.
  final Duration countFor;
  final Random? random;

  @override
  State<PartyScoreCard> createState() => _PartyScoreCardState();
}

class _PartyScoreCardState extends State<PartyScoreCard> with SingleTickerProviderStateMixin {
  // The count takes the first part of the time, the confetti the rest.
  static const _confettiFor = Duration(milliseconds: 3600);

  late final AnimationController _c;
  late final List<_Piece> _pieces;
  late final double _countShare;

  @override
  void initState() {
    super.initState();
    final random = widget.random ?? Random();
    _pieces = [for (var i = 0; i < 70; i++) _Piece(random)];
    final total = widget.countFor + _confettiFor;
    _countShare = widget.countFor.inMilliseconds / total.inMilliseconds;
    _c = AnimationController(vsync: this, duration: total)..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final tier = r.tier;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = still ? 1.0 : _c.value;
        final count = (t / _countShare).clamp(0.0, 1.0);
        final shown = (r.score * Curves.easeOutCubic.transform(count)).round();
        final done = count >= 1;
        // After the count, the confetti falls over the whole stage.
        final rain = done && r.score >= confettiFrom && !still ? ((t - _countShare) / (1 - _countShare)).clamp(0.0, 1.0) : -1.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (rain >= 0 && rain < 1) IgnorePointer(child: CustomPaint(key: const Key('party-confetti'), painter: _ConfettiPainter(_pieces, rain))),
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
                        shown.toString().padLeft(2, '0'),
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
                        '${r.singer} • ${r.auto ? 'auto score' : '${r.votes} guest vote${r.votes == 1 ? '' : 's'}'}',
                        key: const Key('party-score-by'),
                        style: const TextStyle(color: Colors.white54, fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      if (widget.hint.isNotEmpty) Text(widget.hint, style: const TextStyle(color: Colors.white38, fontSize: 12)),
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
        delay = r.nextDouble() * 0.35,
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
  _ConfettiPainter(this.pieces, this.t);

  final List<_Piece> pieces;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in pieces) {
      final u = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (u <= 0) continue;
      final y = -20 + (size.height + 40) * u * p.speed.clamp(0.0, 1.3) / 1.3 * 1.3;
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
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
