import 'package:flutter/material.dart';

import '../haptics.dart';

/// A sideways swipe anywhere on [child]: to the left for the next song, to the right for the one before.
/// Sliders and the lyrics keep their own gestures.
class SwipeSongs extends StatefulWidget {
  const SwipeSongs({super.key, required this.child, required this.onNext, required this.onPrevious, this.enabled = true});

  final Widget child;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final bool enabled;

  @override
  State<SwipeSongs> createState() => _SwipeSongsState();
}

class _SwipeSongsState extends State<SwipeSongs> {
  double _travelled = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _travelled = 0,
      onHorizontalDragUpdate: (d) => _travelled += d.delta.dx,
      onHorizontalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        // A real swipe: far enough, or quick.
        if (_travelled.abs() < 80 && speed.abs() < 500) return;
        final way = speed.abs() >= 500 ? speed : _travelled;
        Haptics.selection();
        way < 0 ? widget.onNext() : widget.onPrevious();
      },
      child: widget.child,
    );
  }
}
