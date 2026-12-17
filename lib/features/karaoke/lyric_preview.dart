/// A few sample words as the song screen would show them, going round: for the settings, so a change is seen as it is made.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'lyric_stage.dart';
import 'stage_backdrop.dart';

class LyricPreview extends StatefulWidget {
  const LyricPreview({super.key, this.backdrop});

  /// The look chosen: how the lines come in, how long one stays, how dark behind them (null: as the app starts).
  final StageBackdrop? backdrop;

  @override
  State<LyricPreview> createState() => _LyricPreviewState();
}

class _LyricPreviewState extends State<LyricPreview> {
  static final _lines = [
    for (final (i, words) in ['Sing it loud and', 'sing it clear', 'This is how your', 'words appear'].indexed)
      StageLine([for (final (j, w) in words.split(' ').indexed) StageWord(800 + i * 2400 + j * 550, '$w ')]),
  ];
  static const _length = 11000, _step = 100;

  final _at = ValueNotifier<int>(0);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = 1600;
    } else {
      _timer = Timer.periodic(const Duration(milliseconds: _step), (_) => _at.value = (_at.value + _step) % _length);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Drawn as on a phone held sideways, then made small: everything keeps its proportions.
    const size = Size(780, 390);
    return AspectRatio(
      aspectRatio: size.aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: FittedBox(
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(size: size),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const StageBackdropView(backdrop: StageBackdrop(kind: BackdropKind.asset, path: 'assets/backgrounds/glow.jpg', layout: StageLayout.twoLines)),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: StageTwoLines(
                          lines: _lines,
                          position: _at,
                          dim: widget.backdrop?.dim ?? StageBackdrop.defaultDim,
                          effect: widget.backdrop?.effect ?? LyricEffect.fadeRise,
                          hold: Duration(milliseconds: widget.backdrop?.holdMs ?? StageBackdrop.defaultHoldMs),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
