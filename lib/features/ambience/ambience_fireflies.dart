/// Two small fireflies drifting at the corner of the sounds the owner added.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// How the fireflies look: [size] and [brightness] are multipliers the owner sets (1 is the usual size).
class FireflyLook {
  const FireflyLook({this.on = true, this.size = 1, this.brightness = 0.8});

  final bool on;
  final double size;
  final double brightness;

  static const minSize = 0.5, maxSize = 2.0, minBrightness = 0.2, maxBrightness = 1.0;

  FireflyLook copyWith({bool? on, double? size, double? brightness}) =>
      FireflyLook(on: on ?? this.on, size: size ?? this.size, brightness: brightness ?? this.brightness);
}

/// One clock for every firefly on screen, so many tiles do not each run a timer of their own. It only
/// asks for frames while a firefly is shown.
class FireflyClock extends ChangeNotifier {
  FireflyClock._();

  static final shared = FireflyClock._();

  /// Off (tests set this) and the fireflies hold still instead of moving.
  static bool motion = true;

  final _watch = Stopwatch()..start();
  var _users = 0;
  var _waiting = false;

  double get seconds => _watch.elapsedMicroseconds / 1e6;

  void attach() {
    _users++;
    _next();
  }

  void detach() => _users--;

  void _next() {
    if (_waiting || _users <= 0 || !motion) return;
    _waiting = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _waiting = false;
      if (_users <= 0) return;
      notifyListeners();
      _next();
    });
  }
}

/// The two fireflies, in a box about half the size of a picture's square. Put it at the lower right.
class Fireflies extends StatefulWidget {
  const Fireflies({super.key, required this.side, required this.look, this.seed = 0, this.energy = 1});

  /// How lively they are now, 0 to 1: full while sounds play, low while everything is off.
  final double energy;

  /// The side of the sound's picture.
  final double side;
  final FireflyLook look;

  /// Keeps one sound's fireflies out of step with the next one's.
  final int seed;

  @override
  State<Fireflies> createState() => _FirefliesState();
}

class _FirefliesState extends State<Fireflies> {
  var _attached = false;

  bool get _moving => FireflyClock.motion && !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  void _follow() {
    if (_moving && !_attached) {
      _attached = true;
      FireflyClock.shared.attach();
    } else if (!_moving && _attached) {
      _attached = false;
      FireflyClock.shared.detach();
    }
  }

  @override
  void dispose() {
    if (_attached) FireflyClock.shared.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.side * 0.55;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(box),
            painter: _FireflyPainter(
              clock: FireflyClock.shared,
              moving: _moving,
              look: widget.look,
              scale: widget.side / 68,
              seed: widget.seed,
              energy: widget.energy,
            ),
          ),
        ),
      ),
    );
  }
}

class _FireflyPainter extends CustomPainter {
  _FireflyPainter(
      {required this.clock,
      required this.moving,
      required this.look,
      required this.scale,
      required this.seed,
      required this.energy})
      : super(repaint: clock);

  final double energy;

  final FireflyClock clock;
  final bool moving;
  final FireflyLook look;
  final double scale;
  final int seed;

  // Radius (pixels at the usual tile), how far it wanders, how fast, and where in its path it starts.
  static const _flies = [
    (radius: 3.4, wander: 0.42, speedX: 0.70, speedY: 0.93, glow: 1.3, phase: 0.0),
    (radius: 2.2, wander: 0.34, speedX: 1.10, speedY: 0.61, glow: 1.9, phase: 2.4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = moving ? clock.seconds : 1.5;
    final shift = (seed % 97) * 0.37;
    for (final (i, f) in _flies.indexed) {
      final x = size.width * (0.5 + f.wander * sin(t * f.speedX + f.phase + shift));
      final y = size.height * (0.5 + f.wander * sin(t * f.speedY + f.phase * 1.7 + shift * 1.3));
      // It brightens and dims, as a firefly does, and never goes quite dark.
      final pulse = 0.55 + 0.45 * sin(t * f.glow + i * 1.9 + shift);
      final light = (look.brightness * energy * pulse).clamp(0.0, 1.0);
      final r = f.radius * scale * look.size;
      final c = Offset(x, y);
      final halo = Paint()
        ..shader = RadialGradient(colors: [
          const Color(0xFFFFEE58).withValues(alpha: 0.55 * light),
          const Color(0xFFFFEE58).withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: r * 4));
      canvas.drawCircle(c, r * 4, halo);
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFF59D).withValues(alpha: (0.3 + 0.7 * light).clamp(0.0, 1.0)));
    }
  }

  @override
  bool shouldRepaint(_FireflyPainter old) =>
      old.look != look || old.moving != moving || old.scale != scale || old.seed != seed || old.energy != energy;
}
