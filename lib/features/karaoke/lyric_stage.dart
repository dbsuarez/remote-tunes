/// The full-screen words: nothing on the screen but the lyrics over a background, in big type that can be read on a
/// moving video. A tap shows a bar for a few seconds (close, songs, background, and what the owner of the screen puts
/// in it); the list of songs slides in from the right. Used for karaoke songs and for the words of ordinary songs.
library;

import 'duet.dart';
import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backdrop_fit.dart';
import 'backdrop_picker.dart';
import 'lyric_font.dart';
import 'lyric_look.dart';
import 'stage_backdrop.dart';
import 'sung_text.dart';

class StageWord {
  const StageWord(this.ms, this.text);

  /// When it is sung, in milliseconds from the start of the song.
  final int ms;
  final String text;
}

/// One line of the words. [words] is the line cut into the pieces that light up as they are sung; a line that is only
/// timed as a whole has one piece.
class StageLine {
  const StageLine(this.words, {this.part, this.singer});

  StageLine.whole(int ms, String text)
      : words = [StageWord(ms, text)],
        part = null,
        singer = null;

  final List<StageWord> words;

  /// In a duet: who sings it, and that singer's name (null: not a duet). See duet.dart.
  final DuetPart? part;
  final String? singer;

  int get startMs => words.first.ms;
  String get text => words.map((w) => w.text).join();
}

/// What the full-screen lyrics can show besides the words. The owner picks which, for the phone upright and for sideways
/// (Settings > Lyrics and online > Full-screen lyrics).
enum StagePart {
  transport('The player buttons', 'Previous, play or pause, next, in the bar.'),
  title('The song name in the bar', 'A small line with the song.'),
  songs('The list of songs', 'The button for the queue or the songs.'),
  background('The background button', 'To change the picture, video or colours.'),
  tapJump('The jump button', 'The button that sets how a tap on a line jumps.'),
  controls('Extra controls', 'Karaoke: speed and key.'),
  intro('The song name at the start', 'Big title with the artist under it, for the first seconds.'),
  cover('The cover art and the title', 'The picture of the album at the top, with the song and the artist.');

  const StagePart(this.label, this.help);

  final String label;
  final String help;
}

/// The parts that are shown (for one way up).
class StageParts {
  const StageParts(this.on);

  final Set<StagePart> on;

  /// Everything is shown, except the cover (it takes room: the owner turns it on).
  static const standard = StageParts({StagePart.transport, StagePart.title, StagePart.songs, StagePart.background, StagePart.tapJump, StagePart.controls, StagePart.intro});

  /// Upright, the cover and the title are shown too (what the old upright view had).
  static const standardUpright = StageParts({StagePart.transport, StagePart.title, StagePart.songs, StagePart.background, StagePart.tapJump, StagePart.controls, StagePart.intro, StagePart.cover});

  bool has(StagePart p) => on.contains(p);

  StageParts toggled(StagePart p, bool shown) {
    final next = {...on};
    shown ? next.add(p) : next.remove(p);
    return StageParts(next);
  }

  /// Kept as the names of the parts that are shown, separated by commas.
  String encode() => [for (final p in StagePart.values) if (on.contains(p)) p.name].join(',');

  /// The parts of [text] (null or empty text: [fallback]).
  static StageParts decode(String? text, StageParts fallback) {
    if (text == null) return fallback;
    final names = text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    return StageParts({for (final p in StagePart.values) if (names.contains(p.name)) p});
  }
}

/// Which parts show, for upright and for sideways. The phone app fills it from the settings; the web page has these.
final stagePartsProvider = Provider<({StageParts upright, StageParts sideways})>((ref) => (upright: StageParts.standardUpright, sideways: StageParts.standard));

/// How a phone chooses a picture or a video for the lyrics background (a file browser). Null where there is none (the web page).
final backdropFilePickerProvider = Provider<Future<String?> Function(BuildContext context, Set<String> extensions, String title)?>((ref) => null);

/// The chooser of [backdropFilePickerProvider] ready for [LyricStage.pickFile], or null when this app has none.
Future<String?> Function(Set<String> extensions, String title)? backdropPickerFor(BuildContext context) {
  try {
    final pick = ProviderScope.containerOf(context, listen: false).read(backdropFilePickerProvider);
    if (pick == null) return null;
    return (extensions, title) => pick(context, extensions, title);
  } catch (_) {
    return null;
  }
}

class LyricStage extends StatefulWidget {
  const LyricStage({
    super.key,
    required this.lines,
    required this.position,
    required this.backdrop,
    required this.onBackdrop,
    required this.onClose,
    this.portrait = false,
    this.onBackdropSettings,
    this.transport,
    this.title = '',
    this.introTitle = '',
    this.introArtist = '',
    this.cover,
    this.songsPanel,
    this.songsLabel = 'Songs',
    this.controls,
    this.pickFile,
    this.emptyText = 'No words for this song.',
    this.lineLead = const Duration(milliseconds: 800),
    this.embedded = false,
    this.onExpand,
    this.onSeek,
    this.look,
  });

  /// How the words look (null: as this phone's owner chose).
  final LyricLook? look;

  final List<StageLine> lines;

  /// Where the song is, in milliseconds.
  final ValueListenable<int> position;
  final StageBackdrop backdrop;
  final ValueChanged<StageBackdrop> onBackdrop;
  final VoidCallback onClose;

  /// The phone is held upright (the background chosen is then the upright one, if it has its own).
  final bool portrait;

  /// Told when the background sheet was closed without a choice but its settings changed: the background is read again.
  final VoidCallback? onBackdropSettings;
  final String title;

  /// The song's name (big) and its artist (under it), shown over the words at the start of the song. Empty: not shown.
  final String introTitle;
  final String introArtist;

  /// The picture of the album, for the *cover art and title* part (with [introTitle] and [introArtist] beside it). Null: none.
  final Widget? cover;

  /// How long into the song they stay (they fade out at the end of it).
  static const introFor = Duration(seconds: 8);

  /// The list of songs that slides in (null: no button for it). It is given a function that closes it.
  final Widget Function(BuildContext context, VoidCallback close)? songsPanel;
  final String songsLabel;

  /// What goes in the bar besides the buttons: play, a speed, a key.
  final Widget? controls;

  /// The play, previous and next buttons: they sit in the middle of the bar's one row, the buttons of the stage on its two sides.
  final Widget? transport;

  /// Chooses a file of the kinds given, to use as a picture or video behind the words (null: only what the app has).
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;
  final String emptyText;

  /// A line shows this long before its first word, to be read in time.
  final Duration lineLead;

  /// Shown in a part of the screen (beside other things): the button of the bar then makes it bigger ([onExpand])
  /// instead of closing it, and there is no list of songs.
  final bool embedded;
  final VoidCallback? onExpand;

  /// A tap on a line asks to go to it (whole seconds of the song); null: lines are not tapped.
  final ValueChanged<int>? onSeek;

  @override
  State<LyricStage> createState() => _LyricStageState();
}

enum _SeekTap { double, single, off }

class _LyricStageState extends State<LyricStage> {
  bool _bar = false;
  bool _songs = false;
  Timer? _hide;
  final _barKey = GlobalKey();
  double _barHeight = 260;

  /// How a line takes the song to it: a double tap (a single tap still brings up the bar), a single tap (then the bar comes
  /// with a long press), or not at all. The button in the bar goes round the three (kept between visits).
  _SeekTap _tapSeek = _SeekTap.double;
  static const _tapSeekKey = 'lyric_stage_tap_seek';
  static const _tapModeKey = 'lyric_stage_tap_mode';

  @override
  void initState() {
    super.initState();
    unawaited(LyricFont.ensureLoaded());
    unawaited(LyricLook.load());
    SharedPreferences.getInstance().then((p) {
      final name = p.getString(_tapModeKey);
      // An older version only had on/off: off stays off; on becomes the new double tap.
      final mode = _SeekTap.values.where((m) => m.name == name).firstOrNull ?? (p.getBool(_tapSeekKey) == false ? _SeekTap.off : _SeekTap.double);
      if (mounted && mode != _tapSeek) setState(() => _tapSeek = mode);
    }).catchError((Object _) {});
  }

  void _setTapSeek(_SeekTap mode) {
    setState(() => _tapSeek = mode);
    _showBar();
    SharedPreferences.getInstance().then((p) => p.setString(_tapModeKey, mode.name)).catchError((Object _) => false);
  }

  static const _barFor = Duration(seconds: 4);

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _showBar() {
    _hide?.cancel();
    setState(() => _bar = true);
    _hide = Timer(_barFor, () {
      if (mounted && !_songs) setState(() => _bar = false);
    });
  }

  void _toggleBar() => _bar ? setState(() => _bar = false) : _showBar();

  void _setSongs(bool open) {
    setState(() {
      _songs = open;
      if (open) _bar = false;
    });
  }

  Future<void> _chooseBackdrop() async {
    _hide?.cancel();
    final chosen = await showModalBottomSheet<StageBackdrop>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => BackdropSheet(current: widget.backdrop, pickFile: widget.pickFile, portrait: widget.portrait),
    );
    if (chosen != null) {
      widget.onBackdrop(chosen);
    } else {
      widget.onBackdropSettings?.call();
    }
    if (mounted) _showBar();
  }

  /// The room the cover takes at the top, upright (the words start below it).
  static const _coverRoom = 72.0;

  /// The parts to show for the way up this stage is held (the settings of the app; all of them where there are none).
  StageParts _partsOf(BuildContext context) {
    try {
      final p = ProviderScope.containerOf(context, listen: false).read(stagePartsProvider);
      return widget.portrait ? p.upright : p.sideways;
    } catch (_) {
      return widget.portrait ? StageParts.standardUpright : StageParts.standard;
    }
  }

  /// The bar's real height (from the last frame), so what rises above it clears it exactly.
  void _measureBar() {
    final h = (_barKey.currentContext?.findRenderObject() as RenderBox?)?.size.height;
    if (h != null && h > 0 && (h - _barHeight).abs() > 1 && mounted) setState(() => _barHeight = h);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureBar());
    final size = MediaQuery.sizeOf(context);
    final panelWidth = (size.width * 0.85).clamp(240.0, 360.0);
    final parts = _partsOf(context);
    final songsPanel = widget.embedded || !parts.has(StagePart.songs) ? null : widget.songsPanel;
    final transport = parts.has(StagePart.transport) ? widget.transport : null;
    final showCover = parts.has(StagePart.cover) && widget.cover != null && !widget.embedded;
    // The buttons on the sides: with buttons in the middle they share what is left equally (so those stay centred); with only a
    // title they take what they need and the title gets the rest (a narrow phone has room for all of them).
    Widget side(Alignment at, Widget child) => transport != null ? Expanded(child: Align(alignment: at, child: child)) : child;
    return Stack(
      fit: StackFit.expand,
      children: [
        StageBackdropView(backdrop: widget.backdrop),
        GestureDetector(
          key: const Key('stage-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: _songs ? () => _setSongs(false) : _toggleBar,
          onLongPress: _songs ? null : _toggleBar,
          child: SafeArea(
            // With the two lines at the bottom the bar would cover them: they rise above it while it is up.
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.only(
                top: showCover && widget.portrait && widget.backdrop.layout != StageLayout.twoLines ? _coverRoom : 0,
                bottom: _bar && widget.backdrop.layout == StageLayout.twoLines ? _barHeight : 0,
              ),
              child: widget.backdrop.layout == StageLayout.twoLines
                // Like a karaoke screen: two lines at the bottom, the rest of the screen left to the picture or video.
                ? (widget.lines.isEmpty
                    ? Center(child: Text(widget.emptyText, key: const Key('stage-empty'), style: const TextStyle(color: Colors.white70, fontSize: 18)))
                    : Align(alignment: Alignment.bottomCenter, child: StageTwoLines(lines: widget.lines, position: widget.position, dim: widget.backdrop.dim, effect: widget.backdrop.effect, look: widget.look, hold: Duration(milliseconds: widget.backdrop.holdMs), lead: widget.lineLead, onSeek: _tapSeek == _SeekTap.off ? null : widget.onSeek, doubleTap: _tapSeek == _SeekTap.double)))
                : StageWords(lines: widget.lines, position: widget.position, look: widget.look, lead: widget.lineLead, empty: widget.emptyText, onSeek: _tapSeek == _SeekTap.off ? null : widget.onSeek, doubleTap: _tapSeek == _SeekTap.double),
            ),
          ),
        ),
        // A thin strip at the right edge: drag it to bring in the list of songs.
        if (songsPanel != null && !_songs)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 22,
            child: GestureDetector(
              key: const Key('stage-edge'),
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (d) {
                if (d.delta.dx < -6) _setSongs(true);
              },
            ),
          ),
        if (showCover)
          Positioned(
            key: const Key('stage-cover'),
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: IgnorePointer(
                // As in the old full-screen lyrics: the small cover on the left, the song's name and the artist under it beside it.
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.portrait ? double.infinity : 420),
                    child: Row(
                      children: [
                        SizedBox(width: 48, height: 48, child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: 320, height: 320, child: widget.cover))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.introTitle.isNotEmpty) Text(widget.introTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 6, color: Colors.black)])),
                              if (widget.introArtist.isNotEmpty) Text(widget.introArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.white70, shadows: const [Shadow(blurRadius: 6, color: Colors.black)])),
                            ],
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
        if (widget.introTitle.isNotEmpty && parts.has(StagePart.intro) && !showCover)
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<int>(
                valueListenable: widget.position,
                builder: (context, ms, _) => AnimatedOpacity(
                  key: const Key('stage-intro'),
                  duration: const Duration(milliseconds: 700),
                  opacity: ms < LyricStage.introFor.inMilliseconds ? 1 : 0,
                  child: Align(
                    alignment: const Alignment(0, -0.3),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Outlined(spans: [TextSpan(text: widget.introTitle, style: const TextStyle(color: Colors.white))], fontSize: widget.portrait ? 34 : 44, weight: FontWeight.w900),
                          if (widget.introArtist.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _Outlined(spans: [TextSpan(text: widget.introArtist, style: const TextStyle(color: Colors.white70))], fontSize: widget.portrait ? 20 : 26, weight: FontWeight.w600),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        // The bar.
        AnimatedPositioned(
          duration: const Duration(milliseconds: 180),
          left: 0,
          right: 0,
          // Hidden means fully below the screen, whatever its height is (the karaoke bar has speed and key rows too).
          bottom: _bar ? 0 : -(_barHeight + 24),
          child: IgnorePointer(
            ignoring: !_bar,
            child: Listener(
              onPointerDown: (_) => _showBar(),
              child: Material(
                key: _barKey,
                color: Colors.black.withValues(alpha: 0.6),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // With buttons in the middle the title is a small line of its own, centred; with none it fills the middle.
                        if (transport != null && widget.title.isNotEmpty && parts.has(StagePart.title))
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(widget.title, key: const Key('stage-title'), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                          ),
                        Row(
                          children: [
                            side(
                              Alignment.centerLeft,
                              IconButton(
                                key: const Key('stage-close'),
                                tooltip: widget.embedded ? 'Full screen' : 'Close',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(widget.embedded ? Icons.fullscreen_rounded : Icons.fullscreen_exit_rounded),
                                onPressed: widget.embedded ? widget.onExpand : widget.onClose,
                              ),
                            ),
                            if (transport != null)
                              transport
                            else
                              Expanded(child: parts.has(StagePart.title) ? Text(widget.title, key: const Key('stage-title'), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center) : const SizedBox.shrink()),
                            side(
                              Alignment.centerRight,
                              Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.onSeek != null && parts.has(StagePart.tapJump))
                                      IconButton(
                                        key: const Key('stage-tapseek'),
                                        tooltip: switch (_tapSeek) {
                                          _SeekTap.double => 'Double-tap a line to jump (tap for single tap)',
                                          _SeekTap.single => 'Tap a line to jump (tap to turn off)',
                                          _SeekTap.off => 'Jumping to a line is off (tap to turn on)',
                                        },
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(_tapSeek == _SeekTap.off ? Icons.touch_app_outlined : Icons.touch_app_rounded, color: _tapSeek == _SeekTap.off ? Colors.white38 : null),
                                        onPressed: () => _setTapSeek(_SeekTap.values[(_tapSeek.index + 1) % _SeekTap.values.length]),
                                      ),
                                    if (songsPanel != null)
                                      IconButton(key: const Key('stage-songs'), tooltip: widget.songsLabel, visualDensity: VisualDensity.compact, icon: const Icon(Icons.queue_music_rounded), onPressed: () => _setSongs(true)),
                                    if (parts.has(StagePart.background))
                                      IconButton(key: const Key('stage-backdrop'), tooltip: 'Background', visualDensity: VisualDensity.compact, icon: const Icon(Icons.wallpaper_rounded), onPressed: _chooseBackdrop),
                                  ],
                              ),
                            ),
                          ],
                        ),
                        if (widget.controls != null && parts.has(StagePart.controls)) widget.controls!,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // The list of songs, sliding in from the right.
        if (songsPanel != null) ...[
          if (_songs) Positioned.fill(child: GestureDetector(key: const Key('stage-scrim'), onTap: () => _setSongs(false), child: const ColoredBox(color: Colors.black38))),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            top: 0,
            bottom: 0,
            width: panelWidth,
            right: _songs ? 0 : -panelWidth - 8,
            child: GestureDetector(
              onHorizontalDragUpdate: (d) {
                if (d.delta.dx > 8) _setSongs(false);
              },
              child: Material(
                key: const Key('stage-panel'),
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.96),
                child: SafeArea(child: songsPanel(context, () => _setSongs(false))),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The lines of the words as a column that scrolls up as the song goes: the line being sung is lit word by word (in a soft
/// dark band), the lines already sung stay above it a little dimmer, the ones to come are below, and each turns smoothly.
/// A line that has been sung stays lit until the next one starts.
/// When no words are to be seen, in ms of the song (the last one never ends: null): a stretch of [restMs] or more without a word,
/// and all that follows the last one. They go a moment after the word before, and are back in time for the 3-2-1.
/// Empty for lyrics that are only timed a line at a time: how long a line is sung is not known there.
List<({int from, int? to})> wordRests(List<StageLine> lines, int restMs) {
  if (restMs <= 0 || !lines.any((l) => l.words.length > 1)) return const [];
  final at = [for (final l in lines) for (final w in l.words) if (w.text.trim().isNotEmpty) w.ms]..sort();
  if (at.isEmpty) return const [];
  return [
    for (var i = 1; i < at.length; i++)
      // (Not for less than two seconds: they would only flicker.)
      if (at[i] - at[i - 1] >= restMs && at[i] - at[i - 1] >= 10000) (from: at[i - 1] + 3000, to: at[i] - 5000),
    (from: at.last + 4000, to: null),
  ];
}

/// Takes [child] (the words) away while nobody sings.
class _Resting extends StatefulWidget {
  const _Resting({required this.lines, required this.position, required this.rest, required this.child});

  final List<StageLine> lines;
  final ValueListenable<int> position;

  /// [LyricLook.rest].
  final int rest;
  final Widget child;

  @override
  State<_Resting> createState() => _RestingState();
}

class _RestingState extends State<_Resting> {
  late List<({int from, int? to})> _rests = _find();

  List<({int from, int? to})> _find() => wordRests(widget.lines, widget.rest * 1000);

  @override
  void didUpdateWidget(_Resting old) {
    super.didUpdateWidget(old);
    if (!identical(old.lines, widget.lines) || old.rest != widget.rest) _rests = _find();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: widget.position,
        builder: (_, ms, child) {
          final hidden = _rests.any((r) => ms >= r.from && (r.to == null || ms < r.to!));
          return AnimatedOpacity(key: const Key('stage-resting'), opacity: hidden ? 0 : 1, duration: const Duration(milliseconds: 600), child: child);
        },
        child: widget.child,
      );
}

class StageWords extends StatefulWidget {
  const StageWords({super.key, required this.lines, required this.position, this.lead = const Duration(milliseconds: 800), this.empty = '', this.fontScale = 1, this.onSeek, this.doubleTap = false, this.look});

  /// How the words look (null: as this phone's owner chose).
  final LyricLook? look;

  final List<StageLine> lines;
  final ValueListenable<int> position;

  /// The next line starts to come into place this long before it is sung (it is lit only when it starts).
  final Duration lead;
  final String empty;

  /// 1 is the usual size for the screen.
  final double fontScale;

  /// A tap on a line asks to go to it (in whole seconds of the song); null: lines are not tapped.
  final ValueChanged<int>? onSeek;

  /// A line is taken on a double tap, so a single tap goes on to whatever is behind (the bar).
  final bool doubleTap;

  @override
  State<StageWords> createState() => _StageWordsState();
}

class _StageWordsState extends State<StageWords> with TickerProviderStateMixin {
  late final LyricClock _clock;
  final _keys = <int, GlobalKey>{};
  int _active = -1; // the line sung now (or last): lit
  int _focus = 0; // the line scrolled to the middle
  int _lit = 0; // how many of the words of the active line have been sung
  int _scrolledTo = -2;

  @override
  void initState() {
    super.initState();
    _clock = LyricClock(this, widget.position);
    LyricLook.current.addListener(_redraw);
    widget.position.addListener(_follow);
    _follow();
  }

  void _redraw() => setState(() {});

  LyricLook get _look => widget.look ?? LyricLook.current.value;

  @override
  void didUpdateWidget(StageWords old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_follow);
      widget.position.addListener(_follow);
      _clock.follow(widget.position);
    }
    if (old.lines != widget.lines) {
      _keys.clear();
      _scrolledTo = -2;
      _follow();
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_follow);
    LyricLook.current.removeListener(_redraw);
    _clock.dispose();
    super.dispose();
  }

  /// Works out which line is sung and which is in the middle, and redraws only when that changes.
  void _follow() {
    final lines = widget.lines;
    if (lines.isEmpty) return;
    final ms = widget.position.value;
    var active = -1;
    var focus = 0;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startMs <= ms) active = i;
      if (lines[i].startMs - widget.lead.inMilliseconds <= ms) focus = i;
    }
    final lit = active < 0 ? 0 : lines[active].words.where((w) => w.ms <= ms).length;
    if (active != _active || focus != _focus || lit != _lit) {
      setState(() {
        _active = active;
        _focus = focus;
        _lit = lit;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final size = MediaQuery.sizeOf(context);
    final big = (size.shortestSide * 0.085).clamp(26.0, 58.0) * (size.width < 700 ? 0.8 : 1.0) * widget.fontScale * _look.size;
    if (lines.isEmpty) {
      return Center(child: Text(widget.empty, key: const Key('stage-empty'), style: TextStyle(fontSize: big * 0.6, color: Colors.white70)));
    }
    final accent = _look.shownColour == 0 ? Theme.of(context).colorScheme.primary : Color(_look.shownColour);
    // Moves the line for the middle to the middle, smoothly, after this frame.
    if (_focus != _scrolledTo) {
      _scrolledTo = _focus;
      final target = _focus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[target]?.currentContext;
        if (mounted && ctx != null) {
          Scrollable.ensureVisible(ctx, alignment: 0.42, duration: const Duration(milliseconds: 650), curve: Curves.easeInOutCubic);
        }
      });
    }
    final shownActive = _active;
    final words = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          // Room above and below, so any line can be brought to the middle.
          padding: EdgeInsets.symmetric(vertical: box.maxHeight * 0.45, horizontal: 20),
          child: Column(
            children: [
              for (var i = 0; i < lines.length; i++) _line(context, i, lines[i], big, accent, shownActive),
            ],
          ),
        ),
      ),
    );
    return _Resting(lines: lines, position: widget.position, rest: _look.rest, child: words);
  }

  Widget _line(BuildContext context, int i, StageLine line, double big, Color accent, int active) {
    final isActive = i == active;
    // The one sung now is full; the others fade with how far they are from it.
    final reference = active < 0 ? _focus : active;
    final distance = (i - reference).abs();
    final opacity = isActive ? 1.0 : (i < reference ? (0.62 - 0.1 * (distance - 1)).clamp(0.18, 0.62) : (0.6 - 0.1 * (distance - 1)).clamp(0.18, 0.6));
    final words = line.words;
    final lines = widget.lines;
    final lit = isActive ? _lit : (i < reference ? words.length : 0);
    final key = _keys.putIfAbsent(i, GlobalKey.new);
    final tap = widget.onSeek;
    return KeyedSubtree(
      key: key,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap == null || widget.doubleTap ? null : () => tap(line.startMs ~/ 1000),
        onDoubleTap: tap == null || !widget.doubleTap ? null : () => tap(line.startMs ~/ 1000),
        child: AnimatedOpacity(
        duration: const Duration(milliseconds: 450),
        opacity: opacity,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          scale: isActive ? 1.0 : 0.78,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: isActive ? 0.32 : 0), borderRadius: BorderRadius.circular(22)),
              child: _tagged(line, big, isActive && _look.flow
                  ? _Flowing(key: const Key('stage-current'), lines: lines, at: i, clock: _clock, machine: false, look: _look, fontSize: big, accent: _litIn(line, accent))
                  : _Outlined(
                key: i == (active >= 0 ? active : _focus) ? const Key('stage-current') : null,
                spans: [
                  for (var w = 0; w < words.length; w++) TextSpan(text: words[w].text, style: TextStyle(color: w < lit ? (isActive ? _litIn(line, accent) : Colors.white) : Colors.white)),
                ],
                fontSize: big,
                weight: FontWeight.w800,
                edge: _look.outline / LyricLook.usualOutline,
              )),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// The words the way a karaoke screen shows them: two rows at the bottom, the one being sung lit word by word and the one
/// after it on the other row; odd lines stay on the top row, even ones on the bottom row, each replaced once it is sung. Only a band behind the lines is dark ([dim]), so the picture
/// or video above can be watched.
class StageTwoLines extends StatefulWidget {
  const StageTwoLines({super.key, required this.lines, required this.position, required this.dim, this.effect = LyricEffect.fadeRise, this.hold = const Duration(milliseconds: StageBackdrop.defaultHoldMs), this.lead = const Duration(milliseconds: 800), this.fontScale = 1, this.onSeek, this.doubleTap = false, this.look, this.breakMs = lyricBreakMs, this.dots = (start: true, breaks: true)});

  /// Countdown dots before the first word of the song ([start]) and before the words come back after a break ([breaks]): one
  /// goes out each second of the song, the last as the singing starts (a party passes its own rules; elsewhere both).
  final ({bool start, bool breaks}) dots;

  /// This long without words (ms) is a break: the rows show nothing of after it until the last line before it has been read.
  /// A party with a shorter break card passes its own, so a line sung after the break is not shown before it, then hidden by
  /// the card, then shown again.
  final int breakMs;

  /// How the words look (null: as this phone's owner chose).
  final LyricLook? look;

  /// How a line comes in when it replaces the one sung.
  final LyricEffect effect;

  /// How long a sung line stays after the next one starts (it is read to its end), at most until the line after that is near.
  final Duration hold;

  final List<StageLine> lines;
  final ValueListenable<int> position;

  /// How dark the band behind the lines is, 0 to 0.9.
  final double dim;
  final Duration lead;
  final double fontScale;
  final ValueChanged<int>? onSeek;

  /// A line is taken on a double tap, so a single tap goes on to whatever is behind (the bar).
  final bool doubleTap;

  @override
  State<StageTwoLines> createState() => _StageTwoLinesState();
}

/// The break in the singing the rows start afresh after, unless told otherwise ([StageTwoLines.breakMs]).
const lyricBreakMs = 9000;

/// As on a karaoke machine ([LyricLook.breakWait]): a break this long or more already empties the rows...
const lyricMachineBreakMs = 6000;

/// ...and the lines after it come back this long before they are sung (as the first lines of the song do), with the dots.
const lyricComeBackMs = 4000;

/// How many countdown dots there are at most (one a second).
const lyricDots = 4;

/// Where the rows are in the song: the lines shown (from, to: not included; none when equal) and the first line of the part
/// they belong to, or are waiting for ([first]: its first word is not sung yet when [waiting] or the dots count down).
typedef LyricPage = ({int from, int to, int first});

/// As a karaoke machine shows them: the part of the song between breaks of [breakMs] or more comes in [lyricComeBackMs] before
/// its first word (the first part too), stays until its last line has been read ([holdMs] after its last word), and then the
/// rows are empty until the next part comes in; after the last part too.
LyricPage machinePage(List<StageLine> lines, int ms, int holdMs, int breakMs) {
  int sungOf(StageLine l) => l.words.length > 1 ? l.words.last.ms : l.startMs + 4000;
  var from = 0;
  var showFrom = lines.first.startMs - lyricComeBackMs;
  for (var i = 1; i <= lines.length; i++) {
    final end = i == lines.length;
    // A line timed only as a whole is guessed sung in 4 s: it needs the longer break of the rows' own to be sure.
    final need = lines[i - 1].words.length > 1 ? breakMs : max(breakMs, lyricBreakMs);
    if (!end && lines[i].startMs - sungOf(lines[i - 1]) < need) continue;
    final int gone = sungOf(lines[i - 1]) + 1000 + max(holdMs, 1500);
    if (ms < showFrom) return (from: from, to: from, first: from);
    if (ms < gone) return (from: from, to: i, first: from);
    if (end) break;
    from = i;
    showFrom = max<int>(gone, lines[i].startMs - lyricComeBackMs);
  }
  return (from: lines.length, to: lines.length, first: lines.length);
}

/// How many countdown dots show at [ms] before [firstMs] (0: none).
int lyricDotsAt(int firstMs, int ms) {
  final left = firstMs - ms;
  // Only the last few seconds (as the lines come in), never through a whole break.
  if (left <= 0 || left > lyricDots * 1000) return 0;
  return min(lyricDots, (left / 1000).ceil());
}

class _StageTwoLinesState extends State<StageTwoLines> with TickerProviderStateMixin {
  /// The lines shown now, from and to (not included): those between the breaks around [ms] (no words for [breakMs] or more,
  /// from the last word of a line to the first of the next). The page after a break comes in once the last line before it
  /// has been read ([holdMs] after its last word).
  static (int, int) _page(List<StageLine> lines, int ms, int holdMs, int breakMs) {
    var from = 0;
    for (var i = 1; i < lines.length; i++) {
      final words = lines[i - 1].words;
      // A line timed only as a whole (one piece) is taken as sung for a few seconds; one timed word by word, to its last word.
      final sung = words.length > 1 ? words.last.ms : lines[i - 1].startMs + 4000;
      final last = sung + 1000;
      if (lines[i].startMs - sung < breakMs) continue;
      if (ms < last + max(holdMs, 1500)) {
        return (from, i);
      }
      from = i;
    }
    return (from, lines.length);
  }

  late final LyricClock _clock;

  @override
  void initState() {
    super.initState();
    _clock = LyricClock(this, widget.position);
  }

  @override
  void didUpdateWidget(StageTwoLines old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      _clock.follow(widget.position);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<LyricLook>(
        valueListenable: LyricLook.current,
        builder: (context, chosen, _) => _rows(context, widget.look ?? chosen),
      );

  Widget _rows(BuildContext context, LyricLook look) {
    final StageTwoLines(:lines, :position, :dim, :effect, :hold, :lead, :fontScale, :onSeek, :doubleTap) = widget;
    final size = MediaQuery.sizeOf(context);
    // A karaoke machine's letters are large; a bigger screen asks for hardly more.
    final usual = look.machine ? (size.shortestSide * 0.118 * (size.width < 700 ? 0.85 : 1.0) * fontScale.clamp(0.5, 1.08)).clamp(22.0, 120.0) : (size.shortestSide * 0.075).clamp(22.0, 50.0) * (size.width < 700 ? 0.85 : 1.0) * fontScale;
    // Four rows: each a little smaller, so they still fit under the picture.
    final n = look.rows;
    final big = usual * look.size * (n == 4 ? 0.78 : 1.0);
    final accent = look.shownColour != 0 ? Color(look.shownColour) : (look.machine ? const Color(machinePink) : Theme.of(context).colorScheme.primary);
    if (lines.isEmpty) return const SizedBox.shrink();
    final rows = ValueListenableBuilder<int>(
      valueListenable: position,
      builder: (context, ms, _) {
        var active = -1;
        var focus = 0;
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].startMs <= ms) active = i;
          if (lines[i].startMs - lead.inMilliseconds <= ms) focus = i;
        }
        // Two fixed rows, the way karaoke screens do it: the lines 1, 3, 5... always go on the top row and 2, 4, 6... on the bottom
        // row. The line being sung and the one after it are shown; when a line is sung its row is taken by the line after the
        // other one (while line 2 is sung, line 1 gives way to line 3; while line 3 is sung, line 2 gives way to line 4).
        // A row keeps its line until the next one has been sung for a moment ([hold]), so a line can be read to its end; but the
        // line after comes in by the middle of the line being sung at the latest, so the singer always sees what comes next.
        // A long break in the singing starts afresh: once the last line before it has been read, both rows show the two lines
        // after it, the first on the top row (the sung line does not stay on its row through the break).
        // With four rows it is the same, a row in four: lines 1, 5, 9... on the first row, 2, 6, 10... on the second, and so on;
        // a row's line gives way to the one four further on when the line after it is being sung.
        final LyricPage page;
        if (look.breakWait) {
          page = machinePage(lines, ms, hold.inMilliseconds, min(widget.breakMs, lyricMachineBreakMs));
        } else {
          final (f, t) = _page(lines, ms, hold.inMilliseconds, widget.breakMs);
          page = (from: f, to: t, first: f);
        }
        final (:from, :to, :first) = page;
        // The countdown dots: before the first word of the song, and of a part after a break (as the rules say).
        final dotsFor = first == 0 ? widget.dots.start : widget.dots.breaks;
        final dotCount = first < lines.length && dotsFor ? lyricDotsAt(lines[first].startMs, ms) : 0;
        int rowLine(int parity) {
          var e = from + parity;
          if (e >= to) return -1;
          while (e + n < to) {
            final next = lines[e + 1].startMs;
            final words = lines[e + 1].words;
            final end = words.length > 1 ? words.last.ms : lines[e + 2].startMs;
            final half = next + max(0, end - next) ~/ 2;
            final due = min(next + hold.inMilliseconds, half).clamp(next, max(next, lines[e + n].startMs - 300));
            if (due > ms) break;
            e += n;
          }
          return e;
        }

        final shown = [for (var r = 0; r < n; r++) rowLine(r)];
        Widget line(int i) {
          if (i < 0 || i >= lines.length) return SizedBox(height: big * 1.3);
          final words = lines[i].words;
          final lit = i < active ? words.length : (i == active ? words.where((w) => w.ms <= ms).length : 0);
          final tap = onSeek;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap == null || doubleTap ? null : () => tap(lines[i].startMs ~/ 1000),
            onDoubleTap: tap == null || !doubleTap ? null : () => tap(lines[i].startMs ~/ 1000),
            child: _tagged(lines[i], big, look.machine || look.flow
                ? _Flowing(key: i == (active >= 0 ? active : focus) ? const Key('stage-current') : null, lines: lines, at: i, clock: look.flow ? _clock : position, steps: !look.flow, machine: look.machine, look: look, fontSize: big, accent: _litIn(lines[i], accent))
                : _Outlined(
              key: i == (active >= 0 ? active : focus) ? const Key('stage-current') : null,
              spans: [for (var w = 0; w < words.length; w++) TextSpan(text: words[w].text, style: TextStyle(color: w < lit ? _litIn(lines[i], accent) : Colors.white))],
              fontSize: big,
              weight: FontWeight.w800,
              edge: look.outline / LyricLook.usualOutline,
            )),
          );
        }

        // A row's line changes with a short fade and a rise; the other row stays where it is.
        Widget row(int i) => AnimatedSwitcher(
              duration: Duration(milliseconds: switch (effect) { LyricEffect.none => 0, LyricEffect.drop => 450, _ => 350 }),
              switchInCurve: effect == LyricEffect.drop ? Curves.bounceOut : Curves.easeOutCubic,
              // The old line goes at once (the new one is what the effect is about).
              transitionBuilder: (child, animation) => _comeIn(effect, child, animation),
              child: KeyedSubtree(key: ValueKey(i), child: line(i)),
            );

        // The dots float just above the first row: they take no room, so the rows never move for them.
        final dotSize = big * 0.3;
        Widget withDots(Widget rows) => Stack(clipBehavior: Clip.none, children: [
              rows,
              Positioned(left: 0, right: 0, top: -dotSize * 1.8, height: dotSize * 1.8, child: CountdownDots(key: const Key('stage-dots'), count: dotCount, size: dotSize, colour: accent)),
            ]);
        final split = look.place == LyricPlace.split;
        // Room for what is at the top of the screen (the buttons, what plays now).
        final topRoom = size.shortestSide * 0.17;
        Widget placed(int i) => Align(
              alignment: look.place != LyricPlace.sides ? Alignment.center : (i.isEven ? Alignment.centerLeft : Alignment.centerRight),
              heightFactor: 1,
              child: row(i),
            );

        if (look.machine) {
          // Straight on the picture: the edge of the letters keeps them readable.
          Widget fixed(int i) => ConstrainedBox(constraints: BoxConstraints(minHeight: big * 1.35), child: placed(i));
          Widget stack(List<int> rows) => Column(mainAxisSize: MainAxisSize.min, children: [
                for (var r = 0; r < rows.length; r++) ...[if (r > 0) SizedBox(height: big * 0.15), fixed(rows[r])],
              ]);
          return Padding(
            key: const Key('stage-two-lines'),
            padding: EdgeInsets.fromLTRB(16, split ? topRoom : 0, 16, size.shortestSide * 0.04),
            // Top / Bottom: the first half of the rows at the top of the screen, the rest at the bottom.
            child: split
                ? Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [withDots(stack(shown.sublist(0, n ~/ 2))), stack(shown.sublist(n ~/ 2))])
                : withDots(stack(shown)),
          );
        }
        List<Widget> withGaps(List<int> rows) => [for (var r = 0; r < rows.length; r++) ...[if (r > 0) const SizedBox(height: 6), placed(rows[r])]];
        Widget band(List<Widget> rows, {Key? key}) => Container(
              key: key,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: dim), borderRadius: BorderRadius.circular(20)),
              child: Column(mainAxisSize: MainAxisSize.min, children: rows),
            );
        return Padding(
          key: split ? const Key('stage-two-lines') : null,
          padding: EdgeInsets.fromLTRB(16, split ? topRoom : 0, 16, 16),
          child: split
              ? Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [withDots(band(withGaps(shown.sublist(0, n ~/ 2)))), band(withGaps(shown.sublist(n ~/ 2)))])
              : withDots(band(withGaps(shown), key: const Key('stage-two-lines'))),
        );
      },
    );
    return _Resting(lines: lines, position: position, rest: look.rest, child: rows);
  }
}

/// The dots before the words come in, as on a karaoke machine: [count] of [lyricDots] show, one going out each second.
class CountdownDots extends StatelessWidget {
  const CountdownDots({super.key, required this.count, required this.size, required this.colour});

  final int count;
  final double size;
  final Color colour;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: size * 1.8,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var d = 0; d < lyricDots; d++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: size * 0.35),
                child: AnimatedOpacity(
                  opacity: d < count ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colour,
                      border: Border.all(color: Colors.black, width: max(1.5, size * 0.12)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// A line whose colour flows through its letters (or goes a word at a time with [steps]): as on a karaoke machine, or in the
/// app's own colours.
class _Flowing extends StatelessWidget {
  const _Flowing({super.key, required this.lines, required this.at, required this.clock, required this.machine, required this.look, required this.fontSize, required this.accent, this.steps = false});

  final List<StageLine> lines;
  final int at;
  final ValueListenable<num> clock;
  final bool machine;
  final bool steps;
  final double fontSize;
  final Color accent;

  final LyricLook look;

  @override
  Widget build(BuildContext context) {
    final pieces = sungPieces([for (final w in lines[at].words) (ms: w.ms, text: w.text)], at + 1 < lines.length ? lines[at + 1].startMs : null);
    final dark = Colors.black.withValues(alpha: 0.85);
    return ValueListenableBuilder<String?>(
      valueListenable: LyricFont.family,
      builder: (context, family, _) => SungText(
        pieces: steps ? [for (final p in pieces) (text: p.text, fromMs: p.fromMs, toMs: p.fromMs)] : pieces,
        clock: clock,
        style: TextStyle(fontSize: fontSize, fontWeight: family == null ? FontWeight.w800 : FontWeight.w400, fontFamily: family ?? (machine ? machineLyricFont : null), height: 1.2),
        // A light colour keeps the black edge: a white one would not set it off.
        sung: machine ? (fill: accent, edge: accent.computeLuminance() < 0.5 ? Colors.white : Colors.black) : (fill: accent, edge: dark),
        unsung: machine ? (fill: Colors.white, edge: Colors.black) : (fill: Colors.white, edge: dark),
        edgeWidth: (machine ? fontSize * 0.13 : (fontSize * 0.09).clamp(2.0, 5.0)) * look.outline / LyricLook.usualOutline,
        shadow: look.shadow,
        shrink: machine,
      ),
    );
  }
}

/// A line coming in (and the old one going) the way [effect] says.
Widget _comeIn(LyricEffect effect, Widget child, Animation<double> animation) {
  switch (effect) {
    case LyricEffect.none:
      return child;
    case LyricEffect.fade:
      return FadeTransition(opacity: animation, child: child);
    case LyricEffect.slide:
      return FadeTransition(opacity: animation, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.6, 0), end: Offset.zero).animate(animation), child: child));
    case LyricEffect.zoom:
      return FadeTransition(opacity: animation, child: ScaleTransition(scale: Tween<double>(begin: 0.6, end: 1).animate(animation), child: child));
    case LyricEffect.drop:
      return FadeTransition(opacity: animation.drive(CurveTween(curve: const Interval(0, 0.3))), child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, -1.2), end: Offset.zero).animate(animation), child: child));
    case LyricEffect.fadeRise:
      return FadeTransition(opacity: animation, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation), child: child));
  }
}

/// Words with a thin dark outline and a shadow: readable on a bright picture or a busy video. A long line goes on to as many
/// lines as it needs: the words are never cut short.
class _Outlined extends StatelessWidget {
  const _Outlined({super.key, required this.spans, required this.fontSize, required this.weight, this.edge = 1});

  /// How thick the outline is (1: as usual, 0: none).
  final double edge;

  final List<TextSpan> spans;
  final double fontSize;
  final FontWeight weight;
  @override
  Widget build(BuildContext context) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (fontSize * 0.09).clamp(2.0, 5.0) * edge
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black.withValues(alpha: 0.85);
    TextSpan root(TextStyle base) => TextSpan(style: base, children: spans);
    // The font the owner chose (a font of its own is drawn as it is: its file has its weight already).
    return ValueListenableBuilder<String?>(
      valueListenable: LyricFont.family,
      builder: (context, family, _) {
        final base = TextStyle(fontSize: fontSize, fontWeight: family == null ? weight : FontWeight.w400, fontFamily: family, height: 1.2);
        return Stack(
          alignment: Alignment.center,
          children: [
            if (edge > 0) Text.rich(root(base.copyWith(foreground: stroke)), textAlign: TextAlign.center),
            Text.rich(
              root(base.copyWith(shadows: const [Shadow(blurRadius: 8, color: Colors.black54)])),
              textAlign: TextAlign.center,
            ),
          ],
        );
      },
    );
  }
}

/// The choice of what is behind the words, and how dark it is.
class BackdropSheet extends StatefulWidget {
  const BackdropSheet({super.key, required this.current, this.pickFile, this.portrait = false, this.twoLinesOnly = false, this.bgvFolder = StageBackdrop.defaultBgvFolder, this.bgpFolder = StageBackdrop.defaultBgpFolder, this.onChanged, this.backgroundOnly = false});

  /// Only the background (the party's BGV key): how the words come in, stay and look is in the party settings, under Lyrics.
  final bool backgroundOnly;

  /// Each change as it is made (the TV keeps it at once: its Back would otherwise lose it).
  final ValueChanged<StageBackdrop>? onChanged;

  /// The screen only has two lines (the party stage): no choice of layout, the two-lines choices always show.
  final bool twoLinesOnly;

  /// The folder whose videos are listed by themselves (a test points it elsewhere).
  final String bgvFolder;
  final String bgpFolder;

  final StageBackdrop current;

  /// The phone is held upright now.
  final bool portrait;
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;

  @override
  State<BackdropSheet> createState() => _BackdropSheetState();
}

class _BackdropSheetState extends State<BackdropSheet> {
  late StageBackdrop _b = widget.current;
  bool _split = true;

  @override
  void initState() {
    super.initState();
    StageBackdrop.splitByOrientation().then((v) {
      if (mounted) setState(() => _split = v);
    });
  }

  void _use(StageBackdrop b) {
    setState(() => _b = b);
    widget.onChanged?.call(b);
  }

  /// The files of a default folder (BGV videos, BGP pictures), read when this is opened: one tap uses one.
  Future<void> _pickFrom({
    required List<String> files,
    required String root,
    required String title,
    required String emptyText,
    required BackdropKind kind,
    required String listKey,
  }) async {
    final chosen = await pickBackdropFile(context, files: files, root: root, title: title, emptyText: emptyText, video: kind == BackdropKind.video, listKey: listKey, current: _b.kind == kind ? _b.path : null);
    if (chosen != null) _use(_b.copyWith(kind: kind, path: chosen, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0));
  }

  Future<void> _pickBgv() => _pickFrom(
        files: StageBackdrop.bgvVideos(widget.bgvFolder),
        root: widget.bgvFolder,
        title: 'Background videos',
        emptyText: 'No videos found in ${widget.bgvFolder}. Put them there (folders inside are read too).',
        kind: BackdropKind.video,
        listKey: 'bgv-list',
      );

  Future<void> _pickBgp() => _pickFrom(
        files: StageBackdrop.bgpPictures(widget.bgpFolder),
        root: widget.bgpFolder,
        title: 'Background pictures',
        emptyText: 'No pictures found in ${widget.bgpFolder}. Put them there (folders inside are read too).',
        kind: BackdropKind.picture,
        listKey: 'bgp-list',
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget tile(String key, String label, IconData icon, bool selected, VoidCallback onTap) => ChoiceChip(
          key: Key(key),
          avatar: Icon(icon, size: 18),
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Behind the words', style: theme.textTheme.titleMedium),
            SwitchListTile(
              key: const Key('bd-split'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Upright and sideways have their own'),
              subtitle: Text(_split ? (widget.portrait ? 'Changing the background for the phone upright. Turn it sideways for the other one.' : 'Changing the background for the phone sideways. Hold it upright for the other one.') : 'One background for both.'),
              value: _split,
              onChanged: (v) {
                setState(() => _split = v);
                StageBackdrop.setSplitByOrientation(v);
              },
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                tile('bd-aurora', 'Moving colours', Icons.blur_on_rounded, _b.kind == BackdropKind.aurora, () => _use(_b.copyWith(kind: BackdropKind.aurora))),
                tile('bd-plain', 'Dark', Icons.dark_mode_rounded, _b.kind == BackdropKind.plain, () => _use(_b.copyWith(kind: BackdropKind.plain))),
                for (final (path, name) in StageBackdrop.presets)
                  tile('bd-${name.toLowerCase()}', name, Icons.image_rounded, _b.kind == BackdropKind.asset && _b.path == path,
                      () => _use(_b.copyWith(kind: BackdropKind.asset, path: path, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0))),
                tile('bd-bgp', 'BGP pictures…', Icons.photo_library_rounded, false, _pickBgp),
                tile('bd-bgv', 'BGV videos…', Icons.video_library_rounded, false, _pickBgv),
                tile('bd-camera-front', 'Front camera', Icons.camera_front_rounded, _b.kind == BackdropKind.camera && _b.path != 'back', () => _use(_b.copyWith(kind: BackdropKind.camera, path: 'front'))),
                tile('bd-camera-back', 'Back camera', Icons.camera_rear_rounded, _b.kind == BackdropKind.camera && _b.path == 'back', () => _use(_b.copyWith(kind: BackdropKind.camera, path: 'back'))),
                if (widget.pickFile != null) ...[
                  tile('bd-picture', _b.kind == BackdropKind.picture ? 'Other picture (change)' : 'Other picture…', Icons.photo_rounded, _b.kind == BackdropKind.picture, () async {
                    final path = await widget.pickFile!(StageBackdrop.pictureExtensions, 'Choose a picture');
                    if (path != null) _use(_b.copyWith(kind: BackdropKind.picture, path: path, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0));
                  }),
                  tile('bd-video', _b.kind == BackdropKind.video ? 'Other video (change)' : 'Other video…', Icons.movie_rounded, _b.kind == BackdropKind.video, () async {
                    final path = await widget.pickFile!(StageBackdrop.videoExtensions, 'Choose a video');
                    if (path != null) _use(_b.copyWith(kind: BackdropKind.video, path: path, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0));
                  }),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (_b.hasMedia)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('bd-fit'),
                    icon: const Icon(Icons.open_with_rounded, size: 18),
                    label: Text(_b.isPlaced ? 'Fit and move the picture…' : 'Fit and move the picture… (changed)'),
                    onPressed: () async {
                      final placed = await Navigator.of(context).push<StageBackdrop>(MaterialPageRoute(builder: (_) => BackdropFitScreen(backdrop: _b, portrait: widget.portrait)));
                      if (placed != null) _use(placed);
                    },
                  ),
                ),
              ),
            if (!widget.twoLinesOnly && !widget.backgroundOnly) ...[
            Text('The words', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                tile('bd-layout-scroll', 'The whole song, scrolling', Icons.view_agenda_rounded, _b.layout == StageLayout.scroll, () => _use(_b.copyWith(layout: StageLayout.scroll))),
                tile('bd-layout-two', 'Two lines at the bottom', Icons.subtitles_rounded, _b.layout == StageLayout.twoLines, () => _use(_b.copyWith(layout: StageLayout.twoLines))),
              ],
            ),
            ],
            if (!widget.backgroundOnly && (widget.twoLinesOnly || _b.layout == StageLayout.twoLines)) ...[
              const SizedBox(height: 12),
              Text('How the lines come in', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  tile('bd-effect-fadeRise', 'Rise and fade', Icons.vertical_align_top_rounded, _b.effect == LyricEffect.fadeRise, () => _use(_b.copyWith(effect: LyricEffect.fadeRise))),
                  tile('bd-effect-none', 'No effect', Icons.block_rounded, _b.effect == LyricEffect.none, () => _use(_b.copyWith(effect: LyricEffect.none))),
                  tile('bd-effect-fade', 'Fade', Icons.blur_on_rounded, _b.effect == LyricEffect.fade, () => _use(_b.copyWith(effect: LyricEffect.fade))),
                  tile('bd-effect-slide', 'Slide in', Icons.arrow_back_rounded, _b.effect == LyricEffect.slide, () => _use(_b.copyWith(effect: LyricEffect.slide))),
                  tile('bd-effect-zoom', 'Grow', Icons.zoom_out_map_rounded, _b.effect == LyricEffect.zoom, () => _use(_b.copyWith(effect: LyricEffect.zoom))),
                  tile('bd-effect-drop', 'Drop', Icons.arrow_downward_rounded, _b.effect == LyricEffect.drop, () => _use(_b.copyWith(effect: LyricEffect.drop))),
                ],
              ),
              const SizedBox(height: 12),
              Text('How long a line stays after the next one starts', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final ms in StageBackdrop.holdChoices)
                    tile('bd-hold-$ms', ms == 0 ? 'At once' : '${ms / 1000} s', Icons.timer_outlined, _b.holdMs == ms, () => _use(_b.copyWith(holdMs: ms))),
                ],
              ),
            ],
            if (!widget.backgroundOnly) ...[
            const SizedBox(height: 12),
            Text(widget.twoLinesOnly || _b.layout == StageLayout.twoLines ? 'How dark behind the words' : 'How dark', style: theme.textTheme.labelLarge),
            Slider(
              key: const Key('bd-dim'),
              value: _b.dim,
              max: 0.9,
              onChanged: (v) => _use(_b.copyWith(dim: v)),
            ),
            Text(widget.twoLinesOnly || _b.layout == StageLayout.twoLines ? 'With the Original look, only the band behind the two lines is dark: the picture or video is seen as it is.' : 'A darker background makes the words easier to read on a bright picture or video.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            const ExpansionTile(
              key: Key('bd-words'),
              tilePadding: EdgeInsets.zero,
              shape: Border(),
              leading: Icon(Icons.lyrics_outlined),
              title: Text('How the words look'),
              children: [LyricLookTiles()],
            ),
            // The fonts are in a folder of the phone; a browser has none.
            if (!kIsWeb) ListTile(
              key: const Key('bd-font'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.text_fields_rounded),
              title: const Text('Lyrics font'),
              subtitle: FutureBuilder<String>(future: lyricFontLabel(), builder: (_, s) => Text(s.data ?? '')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await showLyricFontDialog(context);
                if (mounted) setState(() {});
              },
            ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(key: const Key('bd-done'), onPressed: () => Navigator.pop(context, _b), child: const Text('Done')),
            ),
          ],
        ),
      ),
    );
  }
}

/// The colour a line is lit in: its singer's in a duet.
Color _litIn(StageLine line, Color accent) => line.part == null ? accent : duetColours[line.part]!;

/// A line of a duet has its singer's name above it.
Widget _tagged(StageLine line, double big, Widget words) {
  final part = line.part, singer = line.singer;
  if (part == null || singer == null) return words;
  return Column(mainAxisSize: MainAxisSize.min, children: [
    DuetTag(part: part, singer: singer, fontSize: (big * 0.3).clamp(12.0, 40.0)),
    SizedBox(height: big * 0.08),
    words,
  ]);
}
