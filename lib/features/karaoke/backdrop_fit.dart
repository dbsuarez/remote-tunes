/// Places the picture or video behind the words: a full preview of the background, as it will be, with the words on it; pinch
/// to zoom, drag to move, and buttons to fill the screen, show it whole, or put it back.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'lyric_stage.dart';
import 'stage_backdrop.dart';

class BackdropFitScreen extends StatefulWidget {
  const BackdropFitScreen({super.key, required this.backdrop});

  final StageBackdrop backdrop;

  @override
  State<BackdropFitScreen> createState() => _BackdropFitScreenState();
}

class _BackdropFitScreenState extends State<BackdropFitScreen> {
  late StageBackdrop _b = widget.backdrop;

  // Where the gesture began.
  double _zoom0 = 1;
  double _dx0 = 0;
  double _dy0 = 0;
  Offset _focal0 = Offset.zero;

  /// What the words look like on this background, to see where they land.
  static final _sample = [
    StageLine.whole(0, 'This is how the words will look'),
    StageLine.whole(4000, 'on top of your picture or video'),
    StageLine.whole(8000, 'in the place you choose'),
    StageLine.whole(12000, 'as the song goes on'),
  ];
  final ValueListenable<int> _at = ValueNotifier<int>(1500);

  void _start(ScaleStartDetails d) {
    _zoom0 = _b.zoom;
    _dx0 = _b.dx;
    _dy0 = _b.dy;
    _focal0 = d.focalPoint;
  }

  void _update(ScaleUpdateDetails d, Size size) {
    setState(() {
      _b = _b.copyWith(
        zoom: _zoom0 * d.scale,
        dx: _dx0 + (d.focalPoint.dx - _focal0.dx) / size.width,
        dy: _dy0 + (d.focalPoint.dy - _focal0.dy) / size.height,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final two = _b.layout == StageLayout.twoLines;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            key: const Key('fit-area'),
            behavior: HitTestBehavior.opaque,
            onScaleStart: _start,
            onScaleUpdate: (d) => _update(d, size),
            child: StageBackdropView(backdrop: _b),
          ),
          // The words, only to look at.
          IgnorePointer(
            child: SafeArea(
              child: two
                  ? Align(alignment: Alignment.bottomCenter, child: StageTwoLines(lines: _sample, position: _at, dim: _b.dim))
                  : StageWords(lines: _sample, position: _at),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Material(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('Pinch to zoom, drag to move', key: const Key('fit-hint'), style: theme.textTheme.bodyMedium),
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: two ? size.height * 0.3 : 12),
                child: Material(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(28),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 4,
                      children: [
                        TextButton(key: const Key('fit-cancel'), onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                        TextButton(key: const Key('fit-fill'), onPressed: () => setState(() => _b = _b.copyWith(fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0)), child: const Text('Fill the screen')),
                        TextButton(key: const Key('fit-whole'), onPressed: () => setState(() => _b = _b.copyWith(fit: BackdropFit.whole, zoom: 1, dx: 0, dy: 0)), child: const Text('Show it whole')),
                        TextButton(key: const Key('fit-reset'), onPressed: _b.isPlaced ? null : () => setState(() => _b = _b.copyWith(fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0)), child: const Text('Reset')),
                        FilledButton(key: const Key('fit-done'), onPressed: () => Navigator.pop(context, _b), child: const Text('Done')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
