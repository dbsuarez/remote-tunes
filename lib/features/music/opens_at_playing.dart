import 'package:flutter/material.dart';

/// A queue list that opens with the song playing in the middle. It moves only
/// when it is opened: scrolling through it is not undone by a change of song.
class OpensAtPlaying extends StatefulWidget {
  const OpensAtPlaying({
    super.key,
    required this.count,
    required this.current,
    required this.rowHeight,
    required this.itemBuilder,
    this.listKey,
  });

  final int count;

  /// The position of the song playing (-1: none, the list starts at the top).
  final int current;

  /// Every row is this tall (more with large text), so no row has to be measured.
  final double rowHeight;

  final IndexedWidgetBuilder itemBuilder;
  final Key? listKey;

  @override
  State<OpensAtPlaying> createState() => _OpensAtPlayingState();
}

class _OpensAtPlayingState extends State<OpensAtPlaying> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final row = widget.rowHeight * (scale > 1 ? scale : 1.0);
    return LayoutBuilder(
      builder: (context, box) {
        _scroll ??= ScrollController(initialScrollOffset: _offset(row, box.maxHeight));
        return ListView.builder(
          key: widget.listKey,
          controller: _scroll,
          itemExtent: row,
          itemCount: widget.count,
          itemBuilder: widget.itemBuilder,
        );
      },
    );
  }

  double _offset(double row, double view) {
    if (widget.current < 0 || !view.isFinite) return 0;
    final end = widget.count * row - view;
    if (end <= 0) return 0;
    return (widget.current * row - view / 2 + row / 2).clamp(0.0, end);
  }
}
