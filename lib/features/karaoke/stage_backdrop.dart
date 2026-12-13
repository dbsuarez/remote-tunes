/// What is behind the words on the full-screen lyrics: a slow moving colour glow, a plain dark screen, one of the
/// pictures of the app, a picture of the owner's, or a video of the owner's (played silently, over and over). A dark
/// layer on top keeps the words readable; how dark is the owner's to set.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../tv/tv_log.dart' show logProblem;
import 'camera_backdrop.dart';

/// `camera`: the live picture of the phone's camera, `path` 'front' or 'back'.
enum BackdropKind { aurora, plain, asset, picture, video, camera }

/// How the words are laid out: the whole song as a column that scrolls up (the whole screen is dimmed), or like a karaoke
/// screen: two lines at the bottom, with only a band behind them dimmed, so a picture or video can be watched.
enum StageLayout { scroll, twoLines }

/// How the two lines come in when a line is replaced: rising while fading in (the first one, as it always was), not at all,
/// fading only, sliding in from the side, growing from small, or dropping from above.
enum LyricEffect { fadeRise, none, fade, slide, zoom, drop }

/// How a picture or video sits in the screen: filling it (the edges that do not fit are cut) or whole (with bars where it does
/// not fill).
enum BackdropFit { fill, whole }

class StageBackdrop {
  const StageBackdrop({
    this.kind = BackdropKind.aurora,
    this.path,
    this.dim = 0.45,
    this.layout = StageLayout.scroll,
    this.effect = LyricEffect.fadeRise,
    this.holdMs = defaultHoldMs,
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

  /// How the lines come in (with the two-lines layout).
  final LyricEffect effect;

  /// How long a sung line stays after the next one starts, so it can be read to its end (two-lines layout), in ms.
  final int holdMs;
  static const defaultHoldMs = 1500;
  static const holdChoices = [0, 1000, 1500, 2000, 3000];

  /// How a picture or video sits, how much it is zoomed (0.1 to 5), and how far it is moved (as a part of the width and of the
  /// height of the screen, -2 to 2).
  final BackdropFit fit;
  final double zoom;
  final double dx;
  final double dy;

  /// True when the picture or video is where it starts (nothing zoomed or moved).
  bool get isPlaced => fit == BackdropFit.fill && zoom == 1 && dx == 0 && dy == 0;

  /// Whether this kind has a picture or video to place.
  bool get hasMedia => kind == BackdropKind.picture || kind == BackdropKind.video || kind == BackdropKind.asset;

  static const zoomRange = (min: 0.1, max: 5.0);

  /// How far it can be moved, in screens.
  static const moveMost = 10.0;

  static const defaultDim = 0.45;

  StageBackdrop copyWith({BackdropKind? kind, String? path, double? dim, StageLayout? layout, LyricEffect? effect, int? holdMs, BackdropFit? fit, double? zoom, double? dx, double? dy}) => StageBackdrop(
        kind: kind ?? this.kind,
        path: path ?? this.path,
        dim: (dim ?? this.dim).clamp(0.0, 0.9),
        layout: layout ?? this.layout,
        effect: effect ?? this.effect,
        holdMs: holdMs ?? this.holdMs,
        fit: fit ?? this.fit,
        zoom: (zoom ?? this.zoom).clamp(zoomRange.min, zoomRange.max),
        dx: (dx ?? this.dx).clamp(-moveMost, moveMost),
        dy: (dy ?? this.dy).clamp(-moveMost, moveMost),
      );

  Map<String, dynamic> toJson() => {
        'k': kind.name,
        if (path != null) 'p': path,
        'd': dim,
        if (layout != StageLayout.scroll) 'l': layout.name,
        if (effect != LyricEffect.fadeRise) 'e': effect.name,
        if (holdMs != defaultHoldMs) 'h': holdMs,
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
    final effect = LyricEffect.values.where((e) => e.name == j['e']).firstOrNull ?? LyricEffect.fadeRise;
    final holdMs = j['h'] is num ? (j['h'] as num).toInt().clamp(0, 10000) : defaultHoldMs;
    final fit = BackdropFit.values.where((f) => f.name == j['f']).firstOrNull ?? BackdropFit.fill;
    double number(Object? v, double def, double min, double max) => v is num && v.isFinite ? v.toDouble().clamp(min, max) : def;
    final zoom = number(j['z'], 1, zoomRange.min, zoomRange.max);
    final dx = number(j['x'], 0, -moveMost, moveMost);
    final dy = number(j['y'], 0, -moveMost, moveMost);
    // The camera is the front one unless 'back' was kept.
    if (kind == BackdropKind.camera) return StageBackdrop(kind: kind, path: path == 'back' ? 'back' : 'front', dim: dim, layout: layout, effect: effect, holdMs: holdMs);
    // A picture or video needs its file.
    if ((kind == BackdropKind.picture || kind == BackdropKind.video || kind == BackdropKind.asset) && path == null) {
      return StageBackdrop(dim: dim, layout: layout, effect: effect, holdMs: holdMs);
    }
    return StageBackdrop(kind: kind, path: path, dim: dim, layout: layout, effect: effect, holdMs: holdMs, fit: fit, zoom: zoom, dx: dx, dy: dy);
  }

  /// The pictures that come with the app.
  static const presets = [
    ('assets/backgrounds/dusk.jpg', 'Dusk'),
    ('assets/backgrounds/glow.jpg', 'Glow'),
  ];

  static const pictureExtensions = {'jpg', 'jpeg', 'png', 'webp'};
  static const videoExtensions = {'mp4', 'mkv', 'webm', 'mov', '3gp', 'm4v', 'vob', 'mpg', 'mpeg'};

  /// The folders the app reads background videos (BGV) and pictures (BGP) from by itself, subfolders too, beside Downloads, Music
  /// and so on. Browsing is only for extra ones.
  static const defaultBgvFolder = '/storage/emulated/0/RemoteTunes/BGV';
  static const defaultBgpFolder = '/storage/emulated/0/RemoteTunes/BGP';

  /// The videos in [folder] and the folders under it, sorted by path (empty when there is no such folder).
  static List<String> bgvVideos([String folder = defaultBgvFolder]) => _filesUnder(folder, videoExtensions);

  /// The folder of the BGV folder a video is in ('' for one that is in no folder of its own).
  static String folderOf(String path, [String root = defaultBgvFolder]) {
    String slashes(String p) => p.replaceAll(r'\', '/');
    final base = slashes(root), p = slashes(path);
    final rel = p.startsWith(base) ? p.substring(base.length).replaceFirst(RegExp('^/'), '') : p;
    final i = rel.lastIndexOf('/');
    return i < 0 ? '' : rel.substring(0, i);
  }

  /// What is left out when the videos take turns: 'Folder/' for a whole folder ('/' for the videos in no folder) or
  /// 'Folder/video.mp4' for one. A set is never changed, always replaced.
  static Set<String> bgvOff = const {};
  static const _offKey = 'karaoke_bgv_off';

  /// The folders chosen in 1.0.102, when it was the ones to use that were kept.
  static const _foldersKey = 'karaoke_bgv_folders';

  static String _folderKey(String folder) => '$folder/';
  static String _videoKey(String path) => '${_folderKey(folderOf(path))}${path.split(RegExp(r'[\\/]')).last}';

  static Future<void> loadBgvChoice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_offKey);
      final old = prefs.getString(_foldersKey);
      Set<String> off = const {};
      if (raw != null) {
        off = {for (final x in jsonDecode(raw) as List) '$x'};
      } else if (old != null) {
        final used = {for (final x in jsonDecode(old) as List) '$x'};
        if (used.isNotEmpty) off = {for (final v in bgvVideos()) if (!used.contains(folderOf(v))) _folderKey(folderOf(v))};
      }
      if (off.length != bgvOff.length || !off.containsAll(bgvOff)) bgvOff = off;
    } catch (_) {}
  }

  static Future<void> _keepBgvChoice(Set<String> off) async {
    bgvOff = off;
    try {
      await (await SharedPreferences.getInstance()).setString(_offKey, jsonEncode(off.toList()));
    } catch (_) {}
  }

  /// Whether a video takes its turn.
  static bool takesTurns(String path) => !bgvOff.contains(_folderKey(folderOf(path))) && !bgvOff.contains(_videoKey(path));

  /// A whole [folder] in or out.
  static Future<void> includeFolder(String folder, bool on) => _keepBgvChoice({
        for (final x in bgvOff) if (x.substring(0, x.lastIndexOf('/') + 1) != _folderKey(folder)) x,
        if (!on) _folderKey(folder),
      });

  /// One video in or out. Taking one of a folder that is out leaves the others of it out: [all] are the videos there are.
  static Future<void> includeVideo(String path, bool on, List<String> all) {
    final folder = folderOf(path);
    final off = {...bgvOff};
    if (off.remove(_folderKey(folder))) off.addAll([for (final v in all) if (folderOf(v) == folder) _videoKey(v)]);
    on ? off.remove(_videoKey(path)) : off.add(_videoKey(path));
    return _keepBgvChoice(off);
  }

  /// Those of [videos] that take turns (none, when all are left out).
  static List<String> onlyChosen(List<String> videos) => [for (final v in videos) if (takesTurns(v)) v];

  /// The pictures in [folder] and the folders under it.
  static List<String> bgpPictures([String folder = defaultBgpFolder]) => _filesUnder(folder, pictureExtensions);

  static List<String> _filesUnder(String folder, Set<String> extensions) {
    try {
      final dir = Directory(folder);
      if (!dir.existsSync()) return const [];
      final found = [
        for (final e in dir.listSync(recursive: true, followLinks: false))
          if (e is File && extensions.contains(e.path.split('.').last.toLowerCase())) e.path,
      ];
      found.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return found;
    } catch (_) {
      return const [];
    }
  }

  static const _key = 'lyric_stage_backdrop';
  static const _portraitKey = 'lyric_stage_backdrop_portrait';
  static const _splitKey = 'lyric_stage_backdrop_split';

  /// Whether the phone standing up has a background of its own (the one it is turned sideways keeps the first). On by default:
  /// until a background is chosen upright, both show the same one.
  static Future<bool> splitByOrientation() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_splitKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setSplitByOrientation(bool on) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_splitKey, on);
    } catch (_) {}
  }

  /// The background kept for this way up ([portrait]: the phone is upright). The music player ([player]) has its own set,
  /// apart from the karaoke one; until it is given one it shows the karaoke background.
  static Future<StageBackdrop> load({bool portrait = false, bool player = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final split = prefs.getBool(_splitKey) ?? true;
      final sets = player ? const ['_player', ''] : const [''];
      String? raw;
      for (final set in sets) {
        raw = (portrait && split ? prefs.getString('$_portraitKey$set') : null) ?? prefs.getString('$_key$set');
        if (raw != null) break;
      }
      if (raw != null) return fromJson(jsonDecode(raw));
    } catch (_) {}
    return const StageBackdrop();
  }

  Future<void> save({bool portrait = false, bool player = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final split = prefs.getBool(_splitKey) ?? true;
      await prefs.setString('${portrait && split ? _portraitKey : _key}${player ? '_player' : ''}', jsonEncode(toJson()));
    } catch (_) {}
  }
}

/// For a screen that shows the lyrics stage: keeps [backdrop] for the way the phone is held, loads the other one when it is
/// turned, and saves a change where it belongs.
mixin StageBackdropHolder<T extends StatefulWidget> on State<T> {
  StageBackdrop backdrop = const StageBackdrop();
  bool? _upright;

  /// True on the music player's screens: they keep backgrounds apart from the karaoke ones.
  bool get backdropForPlayer => false;

  /// Whether the phone is held upright now.
  bool get isUpright => _upright ?? false;

  /// The background that was kept for this way up (a screen may show another instead).
  Future<StageBackdrop> keptBackdrop(bool portrait) => StageBackdrop.load(portrait: portrait, player: backdropForPlayer);

  /// Done when the background kept for this way up has been read and shown.
  Future<void> backdropLoaded = Future.value();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final up = MediaQuery.orientationOf(context) == Orientation.portrait;
    if (up != _upright) {
      _upright = up;
      backdropLoaded = keptBackdrop(up).then((b) {
        if (mounted && _upright == up) setState(() => backdrop = b);
      });
    }
  }

  /// The owner changed the background: shown now, kept for this way up.
  void changeBackdrop(StageBackdrop b) {
    setState(() => backdrop = b);
    b.save(portrait: isUpright, player: backdropForPlayer);
  }

  /// Read again (after the setting that gives each way up its own background was changed).
  Future<void> reloadBackdrop() async {
    final b = await StageBackdrop.load(portrait: isUpright, player: backdropForPlayer);
    if (mounted) setState(() => backdrop = b);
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
      BackdropKind.picture => _picture(backdrop.path!, fit, const _Aurora()),
      BackdropKind.video => _LoopingVideo(key: ValueKey(backdrop.path), path: backdrop.path!, fit: fit),
      BackdropKind.camera => CameraBackdrop(front: backdrop.path != 'back', fallback: const _Aurora()),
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

/// The videos in use, one player for each file however many places show it: the lyrics going full screen or back, a preview
/// opening over them, then change which widget shows the video but not the video, which carries on where it was. A player
/// nobody shows any more is let go after a moment, not at once (the new view is often built just after the old one is gone).
class _VideoPool {
  static final _entries = <String, _PoolEntry>{};

  static Future<VideoPlayerController> acquire(String path) {
    final e = _entries.putIfAbsent(path, () => _PoolEntry(path));
    e.refs++;
    e.letGo?.cancel();
    e.letGo = null;
    return e.ready;
  }

  static void release(String path) {
    final e = _entries[path];
    if (e == null) return;
    if (--e.refs > 0) return;
    e.letGo?.cancel();
    e.letGo = Timer(const Duration(seconds: 4), () {
      if (e.refs > 0) return;
      _entries.remove(path);
      e.ready.then((c) => c.dispose(), onError: (Object _) {});
    });
  }
}

class _PoolEntry {
  _PoolEntry(String path) {
    ready = () async {
      final name = path.startsWith('http') ? 'from the phone' : path.split(RegExp(r'[\\/]')).last;
      // Some TVs' video decoders cannot draw into the usual video surface (every video fails at once, as on a Smart TV Pro):
      // then the video is tried again drawn in a view of its own, and every video after it is drawn that way.
      final first = _ownView ? VideoViewType.platformView : VideoViewType.textureView;
      try {
        return await _open(path, first);
      } catch (e) {
        // Kept for Send log (an address is not written down: it holds the key).
        logProblem('playing the background video $name${first == VideoViewType.platformView ? ' (in its own view)' : ''}', e);
        if (first == VideoViewType.platformView || !Platform.isAndroid) {
          _VideoPool._entries.remove(path);
          rethrow;
        }
      }
      try {
        final c = await _open(path, VideoViewType.platformView);
        _ownView = true;
        logProblem('playing the background video $name', 'it plays in its own view; the next videos are drawn that way too');
        return c;
      } catch (e) {
        logProblem('playing the background video $name in its own view', e);
        _VideoPool._entries.remove(path);
        rethrow;
      }
    }();
  }

  /// The videos are drawn in a view of their own (the usual surface failed on this device).
  static bool _ownView = false;

  static Future<VideoPlayerController> _open(String path, VideoViewType view) async {
    // Mixed with the other sound: the song must not stop because a video is behind the words.
    final options = VideoPlayerOptions(mixWithOthers: true);
    // An address (the TV plays the phone's video as it goes) or a file.
    final c = path.startsWith('http')
        ? VideoPlayerController.networkUrl(Uri.parse(path), videoPlayerOptions: options, viewType: view)
        : VideoPlayerController.file(File(path), videoPlayerOptions: options, viewType: view);
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      return c;
    } catch (_) {
      await c.dispose();
      rethrow;
    }
  }

  late final Future<VideoPlayerController> ready;
  int refs = 0;
  Timer? letGo;
}

/// A video file, silent and over and over, covering its space.
class _LoopingVideo extends StatefulWidget {
  const _LoopingVideo({super.key, required this.path, this.fit = BoxFit.cover, this.onSize});

  final String path;
  final BoxFit fit;

  /// Told the size of the video once it is known.
  final ValueChanged<Size>? onSize;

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
      final c = await _VideoPool.acquire(widget.path);
      if (!mounted) {
        _VideoPool.release(widget.path);
        return;
      }
      _c = c;
      widget.onSize?.call(c.value.size);
      setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    if (_c != null || !_failed) _VideoPool.release(widget.path);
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

/// The picture or video of [backdrop] shown whole, as it is, to be marked: tells its size once known.
class BackdropMediaView extends StatefulWidget {
  const BackdropMediaView({super.key, required this.backdrop, required this.onSize});

  final StageBackdrop backdrop;
  final ValueChanged<Size> onSize;

  @override
  State<BackdropMediaView> createState() => _BackdropMediaViewState();
}

class _BackdropMediaViewState extends State<BackdropMediaView> {
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    final b = widget.backdrop;
    final ImageProvider? image = switch (b.kind) {
      BackdropKind.asset => AssetImage(b.path!),
      BackdropKind.picture => FileImage(File(b.path!)),
      _ => null,
    };
    if (image != null) {
      _stream = image.resolve(ImageConfiguration.empty);
      _listener = ImageStreamListener((info, _) => widget.onSize(Size(info.image.width.toDouble(), info.image.height.toDouble())), onError: (_, __) {});
      _stream!.addListener(_listener!);
    }
  }

  @override
  void dispose() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.backdrop;
    return switch (b.kind) {
      BackdropKind.asset => Image.asset(b.path!, fit: BoxFit.fill, errorBuilder: (_, __, ___) => const SizedBox()),
      BackdropKind.picture => _picture(b.path!, BoxFit.fill, const SizedBox()),
      BackdropKind.video => _LoopingVideo(key: ValueKey(b.path), path: b.path!, fit: BoxFit.fill, onSize: widget.onSize),
      _ => const SizedBox(),
    };
  }
}

/// A picture from a file, or (the TV shows the phone's picture as it goes) from an address. One that cannot be shown is written
/// down once for Send log, and [fallback] shows instead.
Widget _picture(String path, BoxFit fit, Widget fallback) {
  Widget failed(Object e) {
    if (_badPictures.add(path)) logProblem('showing the background picture ${path.startsWith('http') ? 'from the phone' : path.split(RegExp(r'[\\/]')).last}', e);
    return fallback;
  }

  return path.startsWith('http')
      ? Image.network(path, fit: fit, gaplessPlayback: true, errorBuilder: (_, e, __) => failed(e))
      : Image.file(File(path), fit: fit, gaplessPlayback: true, errorBuilder: (_, e, __) => failed(e));
}

final _badPictures = <String>{};
