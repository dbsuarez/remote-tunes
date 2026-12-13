import 'dart:math' as math;

import 'package:flutter/material.dart';

/// An empty list, with a small calm animation instead of only words: five soft bars that rise and fall
/// slowly, like a sound at rest. Used wherever a list has nothing in it.
class EmptyStateAnimation extends StatefulWidget {
  const EmptyStateAnimation({super.key, required this.message, this.compact = false, this.action});

  /// Off (tests set this) and the bars hold still instead of moving.
  static bool motion = true;

  final String message;

  /// Smaller, for a list that shares the page with others.
  final bool compact;

  /// The one thing to do about it (a button under the words; null: none).
  final ({String label, IconData icon, VoidCallback onPressed})? action;

  @override
  State<EmptyStateAnimation> createState() => _EmptyStateAnimationState();
}

class _EmptyStateAnimationState extends State<EmptyStateAnimation> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moving = EmptyStateAnimation.motion && !MediaQuery.disableAnimationsOf(context);
    if (moving) {
      if (!_clock.isAnimating) _clock.repeat();
    } else {
      _clock
        ..stop()
        ..value = 0.2;
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface;
    final height = widget.compact ? 52.0 : 84.0;
    return Padding(
      padding: EdgeInsets.all(widget.compact ? 16 : 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('empty-animation'),
                size: Size(height * 1.5, height),
                painter: _RestingBars(_clock, color),
              ),
            ),
          ),
          SizedBox(height: widget.compact ? 8 : 16),
          Text(widget.message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurface.withValues(alpha: 0.78))),
          if (widget.action case final a?) ...[
            SizedBox(height: widget.compact ? 8 : 16),
            FilledButton.tonalIcon(key: const Key('empty-action'), onPressed: a.onPressed, icon: Icon(a.icon), label: Text(a.label)),
          ],
        ],
      ),
    );
  }
}

class _RestingBars extends CustomPainter {
  _RestingBars(this.clock, this.color) : super(repaint: clock);

  final Animation<double> clock;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 5;
    final gap = size.width * 0.07;
    final width = (size.width - gap * (bars - 1)) / bars;
    final t = clock.value * 2 * math.pi;
    for (var i = 0; i < bars; i++) {
      // The middle bar is the tallest; each rises a little after the one before it.
      final base = 0.34 - (i - 2).abs() * 0.06;
      final h = size.height * (base + 0.2 * (0.5 + 0.5 * math.sin(t - i * 0.8)));
      final x = i * (width + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, (size.height - h) / 2, width, h),
        Radius.circular(width / 2),
      );
      canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: 0.28 + 0.16 * (1 - (i - 2).abs() / 2)));
    }
  }

  @override
  bool shouldRepaint(_RestingBars old) => old.color != color;
}
