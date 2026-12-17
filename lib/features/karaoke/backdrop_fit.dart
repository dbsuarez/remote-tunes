/// Chooses which part of a picture or video is seen behind the words. The whole picture or video is shown, with a frame in the
/// shape of the screen over it: what is inside the frame is what will be seen, everything outside is darkened. Drag the frame to
/// move it, pinch (or drag a corner) to make it bigger or smaller. A button shows the result with the words on it.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'lyric_stage.dart';
import 'stage_backdrop.dart';

/// The part of a picture or video that is seen, as a frame over it: its centre ([cx], [cy], as parts of the width and the height
/// of the picture) and its width [w] (as a part of the picture's width). Its height follows from the shape of the screen.
class CropFrame {
  const CropFrame(this.cx, this.cy, this.w);

  final double cx, cy, w;

  static double _a(Size media) => media.width / media.height;

  /// The width of the frame that just covers the screen with the picture (what "fill" does).
  static double coverWidth(Size media, double aspect) => math.min(1.0, aspect / _a(media));

  /// The width of the smallest frame that holds the whole picture (what "whole" does: there are bars where it does not fill).
  static double containWidth(Size media, double aspect) => math.max(1.0, aspect / _a(media));

  /// The smallest frame (zoomed in the most) and the biggest (zoomed out the most).
  static double minWidth(Size media, double aspect) => coverWidth(media, aspect) / StageBackdrop.zoomRange.max;
  static double maxWidth(Size media, double aspect) => math.min(containWidth(media, aspect), coverWidth(media, aspect) / StageBackdrop.zoomRange.min);

  /// The height of the frame as a part of the picture's height.
  double height(Size media, double aspect) => w * _a(media) / aspect;

  CropFrame clamped(Size media, double aspect) => CropFrame(
        cx.clamp(0.0, 1.0),
        cy.clamp(0.0, 1.0),
        w.clamp(minWidth(media, aspect), math.max(minWidth(media, aspect), maxWidth(media, aspect))),
      );

  static CropFrame fill(Size media, double aspect) => CropFrame(0.5, 0.5, coverWidth(media, aspect));
  static CropFrame whole(Size media, double aspect) => CropFrame(0.5, 0.5, maxWidth(media, aspect)).clamped(media, aspect);

  /// The frame that a background already placed (zoomed and moved) shows. [aspect] is the screen's width over its height.
  static CropFrame of(StageBackdrop b, Size media, double aspect) {
    final vw = aspect, vh = 1.0;
    final sc = b.fit == BackdropFit.fill ? math.max(vw / media.width, vh / media.height) : math.min(vw / media.width, vh / media.height);
    final wd = media.width * sc * b.zoom, hd = media.height * sc * b.zoom;
    return CropFrame(0.5 - b.dx * vw / wd, 0.5 - b.dy * vh / hd, vw / wd).clamped(media, aspect);
  }

  /// [b] placed so that this frame is what shows.
  StageBackdrop applyTo(StageBackdrop b, Size media, double aspect) {
    final vw = aspect, vh = 1.0;
    final sc = math.max(vw / media.width, vh / media.height);
    final bw = media.width * sc;
    final wd = vw / w;
    final hd = wd * media.height / media.width;
    var z = wd / bw;
    var dx = -(cx - 0.5) * wd / vw;
    var dy = -(cy - 0.5) * hd / vh;
    if ((z - 1).abs() < 1e-3 && dx.abs() < 1e-3 && dy.abs() < 1e-3) {
      z = 1;
      dx = 0;
      dy = 0;
    }
    return b.copyWith(fit: BackdropFit.fill, zoom: z, dx: dx, dy: dy);
  }
}

class BackdropFitScreen extends StatefulWidget {
  const BackdropFitScreen({super.key, required this.backdrop, this.portrait = false});

  final StageBackdrop backdrop;

  /// The phone is held upright: the frame has the shape of the screen standing up.
  final bool portrait;

  @override
  State<BackdropFitScreen> createState() => _BackdropFitScreenState();
}

class _BackdropFitScreenState extends State<BackdropFitScreen> {
  late final StageBackdrop _b = widget.backdrop;
  Size? _media;
  CropFrame? _f;
  bool _preview = false;

  // The picture as it is drawn in the editor now (set when it is built, used by the gestures).
  double _k = 1;
  Offset _origin = Offset.zero;
  double _aspect = 1;

  // Where the gesture began.
  _Grab _grab = _Grab.move;
  Offset _anchor = Offset.zero;
  Offset _focal0 = Offset.zero;
  CropFrame _f0 = const CropFrame(0.5, 0.5, 1);
  int _fingers = 1;
  double _scale0 = 1;

  /// What the words look like on this background, to see where they land.
  static final _sample = [
    StageLine.whole(0, 'This is how the words will look'),
    StageLine.whole(4000, 'on top of your picture or video'),
    StageLine.whole(8000, 'in the place you choose'),
    StageLine.whole(12000, 'as the song goes on'),
  ];
  final ValueListenable<int> _at = ValueNotifier<int>(1500);

  void _known(Size size) {
    if (_media != null || size.isEmpty) return;
    // Told while the screen is being built: shown after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _media = size;
        _f = CropFrame.of(widget.backdrop, size, _aspect);
      });
    });
  }

  void _set(CropFrame f) {
    final m = _media;
    if (m == null) return;
    setState(() => _f = f.clamped(m, _aspect));
  }

  Rect _frameRect(CropFrame f) {
    final m = _media!;
    final w = f.w * m.width * _k;
    final h = w / _aspect;
    final c = _origin + Offset(f.cx * m.width * _k, f.cy * m.height * _k);
    return Rect.fromCenter(center: c, width: w, height: h);
  }

  void _start(ScaleStartDetails d) {
    final f = _f;
    if (f == null || _media == null) return;
    _focal0 = d.localFocalPoint;
    _f0 = f;
    _grab = _Grab.move;
    _fingers = d.pointerCount;
    _scale0 = 1;
    final r = _frameRect(f);
    // A corner (a big enough touch for a finger): the frame is resized from there, the opposite corner stays.
    for (final (corner, opposite) in [(r.topLeft, r.bottomRight), (r.topRight, r.bottomLeft), (r.bottomLeft, r.topRight), (r.bottomRight, r.topLeft)]) {
      if ((d.localFocalPoint - corner).distance < 40 && d.pointerCount == 1) {
        _grab = _Grab.corner;
        _anchor = opposite;
        _focal0 = corner + (d.localFocalPoint - corner);
        return;
      }
    }
  }

  void _update(ScaleUpdateDetails d) {
    final m = _media;
    if (m == null || _f == null) return;
    final pxW = m.width * _k, pxH = m.height * _k;
    // A finger put down or lifted moves the point everything is measured from: start again from where things are now.
    if (d.pointerCount != _fingers) {
      _fingers = d.pointerCount;
      _f0 = _f!;
      _focal0 = d.localFocalPoint;
      _scale0 = d.scale;
      _grab = _Grab.move;
    }
    if (_grab == _Grab.corner) {
      final p = d.localFocalPoint;
      final signX = p.dx >= _anchor.dx ? 1.0 : -1.0;
      final signY = p.dy >= _anchor.dy ? 1.0 : -1.0;
      final wpx = math.max((p.dx - _anchor.dx).abs(), (p.dy - _anchor.dy).abs() * _aspect);
      final w = (wpx / pxW).clamp(CropFrame.minWidth(m, _aspect), CropFrame.maxWidth(m, _aspect));
      final wp = w * pxW, hp = wp / _aspect;
      final centre = Offset(_anchor.dx + signX * wp / 2, _anchor.dy + signY * hp / 2);
      _set(CropFrame((centre.dx - _origin.dx) / pxW, (centre.dy - _origin.dy) / pxH, w));
      return;
    }
    // Pinching apart zooms in (a smaller frame); dragging moves the frame over the picture.
    final delta = d.localFocalPoint - _focal0;
    _set(CropFrame(_f0.cx + delta.dx / pxW, _f0.cy + delta.dy / pxH, _f0.w / (d.scale / _scale0)));
  }

  StageBackdrop _result() {
    final m = _media, f = _f;
    return m == null || f == null ? _b : f.applyTo(_b, m, _aspect);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    _aspect = size.width / size.height;
    final theme = Theme.of(context);
    if (_preview) return _previewScreen(context, size);
    final m = _media, f = _f;
    return Scaffold(
      backgroundColor: const Color(0xFF101010),
      body: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              // The picture is shown whole, as big as it can be while the biggest frame still fits beside it.
              final area = Rect.fromLTRB(12, 64, box.maxWidth - 12, box.maxHeight - 84);
              Rect picture = Rect.zero;
              if (m != null) {
                final frameMax = CropFrame.maxWidth(m, _aspect) * m.width;
                final regionW = math.max(m.width, frameMax), regionH = math.max(m.height, frameMax / _aspect);
                _k = math.min(area.width / regionW, area.height / regionH);
                _origin = area.center - Offset(m.width * _k / 2, m.height * _k / 2);
                picture = _origin & Size(m.width * _k, m.height * _k);
              }
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (m == null)
                    const Center(child: CircularProgressIndicator())
                  else
                    const SizedBox.shrink(),
                  // The picture or video itself (it is built from the start, so its size is known).
                  Positioned.fromRect(
                    rect: picture,
                    child: BackdropMediaView(key: ValueKey(widget.backdrop.path), backdrop: widget.backdrop, onSize: _known),
                  ),
                  if (m != null && f != null) ...[
                    GestureDetector(
                      key: const Key('fit-area'),
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: _start,
                      onScaleUpdate: _update,
                      child: CustomPaint(key: const Key('fit-frame'), size: Size.infinite, painter: _FramePainter(_frameRect(f))),
                    ),
                    Positioned(
                      left: _frameRect(f).left + 8,
                      top: _frameRect(f).top + 8,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(10)),
                          child: Text('Seen', key: const Key('fit-seen'), style: theme.textTheme.labelSmall?.copyWith(color: Colors.white)),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    TextButton(key: const Key('fit-cancel'), onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    Expanded(
                      child: Text(
                        'What will be seen · ${widget.portrait ? 'upright' : 'sideways'}\nDrag the frame to move it, pinch or drag a corner to zoom',
                        key: const Key('fit-hint'),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    FilledButton(key: const Key('fit-done'), onPressed: m == null ? null : () => Navigator.pop(context, _result()), child: const Text('Done')),
                  ],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(key: const Key('fit-fill'), icon: const Icon(Icons.crop_free_rounded, size: 18), onPressed: m == null ? null : () => _set(CropFrame.fill(m, _aspect)), label: const Text('Fill the screen')),
                    OutlinedButton.icon(key: const Key('fit-whole'), icon: const Icon(Icons.fit_screen_rounded, size: 18), onPressed: m == null ? null : () => _set(CropFrame.whole(m, _aspect)), label: const Text('Show it whole')),
                    TextButton(key: const Key('fit-reset'), onPressed: m == null ? null : () => _set(CropFrame.fill(m, _aspect)), child: const Text('Reset')),
                    FilledButton.tonalIcon(key: const Key('fit-preview'), icon: const Icon(Icons.visibility_rounded, size: 18), onPressed: m == null ? null : () => setState(() => _preview = true), label: const Text('Preview')),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The result, as it will be, with the words on it.
  Widget _previewScreen(BuildContext context, Size size) {
    final b = _result();
    final two = b.layout == StageLayout.twoLines;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          StageBackdropView(backdrop: b),
          IgnorePointer(
            child: SafeArea(
              child: two ? Align(alignment: Alignment.bottomCenter, child: StageTwoLines(lines: _sample, position: _at, dim: b.dim, effect: b.effect, hold: Duration(milliseconds: b.holdMs))) : StageWords(lines: _sample, position: _at),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton.tonalIcon(key: const Key('fit-back'), icon: const Icon(Icons.crop_rounded, size: 18), onPressed: () => setState(() => _preview = false), label: const Text('Back to the frame')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Grab { move, corner }

/// Darkens everything but the frame, and draws the frame: a border, thirds, and a bracket at each corner to take hold of.
class _FramePainter extends CustomPainter {
  _FramePainter(this.frame);

  final Rect frame;

  @override
  void paint(Canvas canvas, Size size) {
    final scrim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(frame);
    canvas.drawPath(scrim, Paint()..color = Colors.black.withValues(alpha: 0.66));
    final thin = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(frame.left + frame.width * i / 3, frame.top), Offset(frame.left + frame.width * i / 3, frame.bottom), thin);
      canvas.drawLine(Offset(frame.left, frame.top + frame.height * i / 3), Offset(frame.right, frame.top + frame.height * i / 3), thin);
    }
    canvas.drawRect(frame, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    final bracket = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.square;
    final len = math.min(26.0, math.min(frame.width, frame.height) / 3);
    void corner(Offset c, double sx, double sy) {
      canvas.drawLine(c, c + Offset(sx * len, 0), bracket);
      canvas.drawLine(c, c + Offset(0, sy * len), bracket);
    }

    corner(frame.topLeft, 1, 1);
    corner(frame.topRight, -1, 1);
    corner(frame.bottomLeft, 1, -1);
    corner(frame.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.frame != frame;
}
