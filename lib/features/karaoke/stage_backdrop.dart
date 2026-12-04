/// What is behind the words on the full-screen lyrics: a slow moving colour glow, a plain dark screen, one of the
/// pictures of the app, a picture of the owner's, or a video of the owner's (played silently, over and over). A dark
/// layer on top keeps the words readable; how dark is the owner's to set.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

enum BackdropKind { aurora, plain, asset, picture, video }

/// How the words are laid out: the whole song as a column that scrolls up (the whole screen is dimmed), or like a karaoke
/// screen: two lines at the bottom, with only a band behind them dimmed, so a picture or video can be watched.
enum StageLayout { scroll, twoLines }

/// How a picture or video sits in the screen: filling it (the edges that do not fit are cut) or whole (with bars where it does
/// not fill).
enum BackdropFit { fill, whole }

class StageBackdrop {
  const StageBackdrop({
    this.kind = BackdropKind.aurora,
    this.path,
    this.dim = 0.45,
    this.layout = StageLayout.scroll,
    this.fit = BackdropFit.fill,
    this.zoom = 1,
    this.dx = 0,
    this.dy = 0,
  });

  final BackdropKind kind;

  /// The asset, picture file or video file.
  final String? path;

  /// How dark the layer over it is, 0 to 0.9 (over the whole screen, or only behind the two lines).
  final double dim;

  final StageLayout layout;

  /// How a picture or video sits, how much it is zoomed (0.3 to 5), and how far it is moved (as a part of the width and of the
  /// height of the screen, -2 to 2).
  final BackdropFit fit;
  final double zoom;
  final double dx;
  final double dy;

  /// True when the picture or video is where it starts (nothing zoomed or moved).
  bool get isPlaced => fit == BackdropFit.fill && zoom == 1 && dx == 0 && dy == 0;

  /// Whether this kind has a picture or video to place.
  bool get hasMedia => kind == BackdropKind.picture || kind == BackdropKind.video || kind == BackdropKind.asset;

  static const zoomRange = (min: 0.3, max: 5.0);

  static const defaultDim = 0.45;

  StageBackdrop copyWith({BackdropKind? kind, String? path, double? dim, StageLayout? layout, BackdropFit? fit, double? zoom, double? dx, double? dy}) => StageBackdrop(
        kind: kind ?? this.kind,
        path: path ?? this.path,
        dim: (dim ?? this.dim).clamp(0.0, 0.9),
        layout: layout ?? this.layout,
        fit: fit ?? this.fit,
        zoom: (zoom ?? this.zoom).clamp(zoomRange.min, zoomRange.max),
        dx: (dx ?? this.dx).clamp(-2.0, 2.0),
        dy: (dy ?? this.dy).clamp(-2.0, 2.0),
      );

  Map<String, dynamic> toJson() => {
        'k': kind.name,
        if (path != null) 'p': path,
        'd': dim,
        if (layout != StageLayout.scroll) 'l': layout.name,
        if (fit != BackdropFit.fill) 'f': fit.name,
        if (zoom != 1) 'z': zoom,
        if (dx != 0) 'x': dx,
        if (dy != 0) 'y': dy,
      };

  static StageBackdrop fromJson(Object? j) {
    if (j is! Map) return const StageBackdrop();
    final kind = BackdropKind.values.where((k) => k.name == j['k']).firstOrNull ?? BackdropKind.aurora;
    final path = j['p'] is String && (j['p'] as String).length < 1000 ? j['p'] as String : null;
    final dim = j['d'] is num ? (j['d'] as num).toDouble().clamp(0.0, 0.9) : defaultDim;
    final layout = StageLayout.values.where((l) => l.name == j['l']).firstOrNull ?? StageLayout.scroll;
    final fit = BackdropFit.values.where((f) => f.name == j['f']).firstOrNull ?? BackdropFit.fill;
    double number(Object? v, double def, double min, double max) => v is num && v.isFinite ? v.toDouble().clamp(min, max) : def;
    final zoom = number(j['z'], 1, zoomRange.min, zoomRange.max);
    final dx = number(j['x'], 0, -2, 2);
    final dy = number(j['y'], 0, -2, 2);
    // A picture or video needs its file.
    if ((kind == BackdropKind.picture || kind == BackdropKind.video || kind == BackdropKind.asset) && path == null) {
      return StageBackdrop(dim: dim, layout: layout);
    }
    return StageBackdrop(kind: kind, path: path, dim: dim, layout: layout, fit: fit, zoom: zoom, dx: dx, dy: dy);
  }

  /// The pictures that come with the app.
  static const presets = [
    ('assets/backgrounds/dusk.jpg', 'Dusk'),
    ('assets/backgrounds/glow.jpg', 'Glow'),
  ];

  static const pictureExtensions = {'jpg', 'jpeg', 'png', 'webp'};
  static const videoExtensions = {'mp4', 'mkv', 'webm', 'mov', '3gp', 'm4v'};

  static const _key = 'lyric_stage_backdrop';

  static Future<StageBackdrop> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) return fromJson(jsonDecode(raw));
    } catch (_) {}
    return const StageBackdrop();
  }

  Future<void> save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(toJson()));
    } catch (_) {}
  }
}

/// Paints [backdrop] with its dark layer, filling its space.
class StageBackdropView extends StatelessWidget {
  const StageBackdropView({super.key, required this.backdrop});

  final StageBackdrop backdrop;

  @override
  Widget build(BuildContext context) {
    final fit = backdrop.fit == BackdropFit.fill ? BoxFit.cover : BoxFit.contain;
    final Widget media = switch (backdrop.kind) {
      BackdropKind.aurora => const _Aurora(),
      BackdropKind.plain => const ColoredBox(color: Colors.black),
      BackdropKind.asset => Image.asset(backdrop.path!, fit: fit, errorBuilder: (_, __, ___) => const _Aurora()),
      BackdropKind.picture => Image.file(File(backdrop.path!), fit: fit, errorBuilder: (_, __, ___) => const _Aurora()),
      BackdropKind.video => _LoopingVideo(key: ValueKey(backdrop.path), path: backdrop.path!, fit: fit),
    };
    // A picture or video can be zoomed and moved (the moving colours and the dark screen have nothing to place).
    final Widget below = !backdrop.hasMedia || backdrop.isPlaced
        ? media
        : LayoutBuilder(
            builder: (context, box) => ClipRect(
              child: Transform(
                key: const Key('stage-placed'),
                alignment: Alignment.center,
                transform: Matrix4.translationValues(backdrop.dx * box.maxWidth, backdrop.dy * box.maxHeight, 0) * Matrix4.diagonal3Values(backdrop.zoom, backdrop.zoom, 1),
                child: SizedBox(width: box.maxWidth, height: box.maxHeight, child: media),
              ),
            ),
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        below,
        // The dark layer over the whole screen, so the words read on a bright picture. With the two lines at the bottom there
        // is none: only the band behind the lines is dark, and the picture or video is seen as it is.
        if (backdrop.layout == StageLayout.scroll) ColoredBox(key: const Key('stage-dim'), color: Colors.black.withValues(alpha: backdrop.dim)),
      ],
    );
  }
}

/// A slow glow of colour, made in code, for when there is no picture or video: it moves, and costs almost nothing.
class _Aurora extends StatefulWidget {
  const _Aurora();

  @override
  State<_Aurora> createState() => _AuroraState();
}

class _AuroraState extends State<_Aurora> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 40));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Left still for people who turned animations off.
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = still ? 0.0 : _c.value * 2 * math.pi;
        Alignment at(double phase, double rx, double ry) => Alignment(math.cos(t + phase) * rx, math.sin(t * 1.3 + phase) * ry);
        return DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xFF080A14)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (final (phase, color) in const [(0.0, Color(0xFF2A5CFF)), (2.1, Color(0xFF9B30FF)), (4.2, Color(0xFF00C2A8))])
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: at(phase, 0.7, 0.6),
                      radius: 0.9,
                      colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0)],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A video file, silent and over and over, covering its space.
class _LoopingVideo extends StatefulWidget {
  const _LoopingVideo({super.key, required this.path, this.fit = BoxFit.cover});

  final String path;
  final BoxFit fit;

  @override
  State<_LoopingVideo> createState() => _LoopingVideoState();
}

class _LoopingVideoState extends State<_LoopingVideo> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      // Mixed with the other sound: the song must not stop because a video is behind the words.
      final c = VideoPlayerController.file(File(widget.path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      _c = c;
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null || !c.value.isInitialized) return const _Aurora();
    return FittedBox(
      fit: widget.fit,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
    );
  }
}
