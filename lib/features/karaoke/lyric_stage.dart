/// The full-screen words: nothing on the screen but the lyrics over a background, in big type that can be read on a
/// moving video. A tap shows a bar for a few seconds (close, songs, background, and what the owner of the screen puts
/// in it); the list of songs slides in from the right. Used for karaoke songs and for the words of ordinary songs.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'stage_backdrop.dart';

class StageWord {
  const StageWord(this.ms, this.text);

  /// When it is sung, in milliseconds from the start of the song.
  final int ms;
  final String text;
}

/// One line of the words. [words] is the line cut into the pieces that light up as they are sung; a line that is only
/// timed as a whole has one piece.
class StageLine {
  const StageLine(this.words);

  StageLine.whole(int ms, String text) : words = [StageWord(ms, text)];

  final List<StageWord> words;

  int get startMs => words.first.ms;
  String get text => words.map((w) => w.text).join();
}

class LyricStage extends StatefulWidget {
  const LyricStage({
    super.key,
    required this.lines,
    required this.position,
    required this.backdrop,
    required this.onBackdrop,
    required this.onClose,
    this.title = '',
    this.songsPanel,
    this.songsLabel = 'Songs',
    this.controls,
    this.pickFile,
    this.emptyText = 'No words for this song.',
    this.lineLead = const Duration(milliseconds: 1200),
    this.embedded = false,
    this.onExpand,
  });

  final List<StageLine> lines;

  /// Where the song is, in milliseconds.
  final ValueListenable<int> position;
  final StageBackdrop backdrop;
  final ValueChanged<StageBackdrop> onBackdrop;
  final VoidCallback onClose;
  final String title;

  /// The list of songs that slides in (null: no button for it). It is given a function that closes it.
  final Widget Function(BuildContext context, VoidCallback close)? songsPanel;
  final String songsLabel;

  /// What goes in the bar besides the buttons: play, a speed, a key.
  final Widget? controls;

  /// Chooses a file of the kinds given, to use as a picture or video behind the words (null: only what the app has).
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;
  final String emptyText;

  /// A line shows this long before its first word, to be read in time.
  final Duration lineLead;

  /// Shown in a part of the screen (beside other things): the button of the bar then makes it bigger ([onExpand])
  /// instead of closing it, and there is no list of songs.
  final bool embedded;
  final VoidCallback? onExpand;

  @override
  State<LyricStage> createState() => _LyricStageState();
}

class _LyricStageState extends State<LyricStage> {
  bool _bar = false;
  bool _songs = false;
  Timer? _hide;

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
      builder: (ctx) => BackdropSheet(current: widget.backdrop, pickFile: widget.pickFile),
    );
    if (chosen != null) widget.onBackdrop(chosen);
    if (mounted) _showBar();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final panelWidth = (size.width * 0.85).clamp(240.0, 360.0);
    final songsPanel = widget.embedded ? null : widget.songsPanel;
    return Stack(
      fit: StackFit.expand,
      children: [
        StageBackdropView(backdrop: widget.backdrop),
        GestureDetector(
          key: const Key('stage-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: _songs ? () => _setSongs(false) : _toggleBar,
          child: SafeArea(child: _Words(lines: widget.lines, position: widget.position, lead: widget.lineLead, empty: widget.emptyText)),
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
        // The bar.
        AnimatedPositioned(
          duration: const Duration(milliseconds: 180),
          left: 0,
          right: 0,
          bottom: _bar ? 0 : -140,
          child: IgnorePointer(
            ignoring: !_bar,
            child: Listener(
              onPointerDown: (_) => _showBar(),
              child: Material(
                color: Colors.black.withValues(alpha: 0.6),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              key: const Key('stage-close'),
                              tooltip: widget.embedded ? 'Full screen' : 'Close',
                              icon: Icon(widget.embedded ? Icons.fullscreen_rounded : Icons.fullscreen_exit_rounded),
                              onPressed: widget.embedded ? widget.onExpand : widget.onClose,
                            ),
                            Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
                            if (songsPanel != null)
                              IconButton(key: const Key('stage-songs'), tooltip: widget.songsLabel, icon: const Icon(Icons.queue_music_rounded), onPressed: () => _setSongs(true)),
                            IconButton(key: const Key('stage-backdrop'), tooltip: 'Background', icon: const Icon(Icons.wallpaper_rounded), onPressed: _chooseBackdrop),
                          ],
                        ),
                        if (widget.controls != null) widget.controls!,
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

/// The lines of the words around the one being sung.
class _Words extends StatelessWidget {
  const _Words({required this.lines, required this.position, required this.lead, required this.empty});

  final List<StageLine> lines;
  final ValueListenable<int> position;
  final Duration lead;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // In a part of the screen the type is a little smaller.
    final big = (size.shortestSide * 0.085).clamp(26.0, 58.0) * (MediaQuery.sizeOf(context).width < 700 ? 0.8 : 1.0);
    if (lines.isEmpty) {
      return Center(child: Text(empty, key: const Key('stage-empty'), style: TextStyle(fontSize: big * 0.6, color: Colors.white70)));
    }
    return ValueListenableBuilder<int>(
      valueListenable: position,
      builder: (context, ms, _) {
        var at = -1;
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].startMs - lead.inMilliseconds <= ms) {
            at = i;
          } else {
            break;
          }
        }
        final shown = at < 0 ? 0 : at;
        String? line(int i) => i >= 0 && i < lines.length ? lines[i].text : null;
        Widget dim(String? t, double scale) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 4),
              child: _Outlined(spans: [TextSpan(text: t ?? '', style: TextStyle(color: Colors.white.withValues(alpha: 0.55)))], fontSize: big * scale, weight: FontWeight.w600),
            );
        final words = lines[shown].words;
        final lit = at < 0 ? 0 : words.where((w) => w.ms <= ms).length;
        final accent = Theme.of(context).colorScheme.primary;
        return Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Column(
              key: ValueKey(shown),
              mainAxisSize: MainAxisSize.min,
              children: [
                dim(line(shown - 1), 0.6),
                const SizedBox(height: 8),
                // A soft dark band behind the line being sung, so it reads on any picture or video.
                DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.32), borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                    child: _Outlined(
                      key: const Key('stage-current'),
                      spans: [for (var i = 0; i < words.length; i++) TextSpan(text: words[i].text, style: TextStyle(color: i < lit ? accent : Colors.white))],
                      fontSize: big,
                      weight: FontWeight.w800,
                      maxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                dim(line(shown + 1), 0.6),
                dim(line(shown + 2), 0.5),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Words with a thin dark outline and a shadow: readable on a bright picture or a busy video.
class _Outlined extends StatelessWidget {
  const _Outlined({super.key, required this.spans, required this.fontSize, required this.weight, this.maxLines = 2});

  final List<TextSpan> spans;
  final double fontSize;
  final FontWeight weight;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (fontSize * 0.09).clamp(2.0, 5.0)
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black.withValues(alpha: 0.85);
    TextSpan root(TextStyle base) => TextSpan(style: base, children: spans);
    final base = TextStyle(fontSize: fontSize, fontWeight: weight, height: 1.2);
    return Stack(
      alignment: Alignment.center,
      children: [
        Text.rich(root(base.copyWith(foreground: stroke)), textAlign: TextAlign.center, maxLines: maxLines, overflow: TextOverflow.ellipsis),
        Text.rich(
          root(base.copyWith(shadows: const [Shadow(blurRadius: 8, color: Colors.black54)])),
          textAlign: TextAlign.center,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

/// The choice of what is behind the words, and how dark it is.
class BackdropSheet extends StatefulWidget {
  const BackdropSheet({super.key, required this.current, this.pickFile});

  final StageBackdrop current;
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;

  @override
  State<BackdropSheet> createState() => _BackdropSheetState();
}

class _BackdropSheetState extends State<BackdropSheet> {
  late StageBackdrop _b = widget.current;

  void _use(StageBackdrop b) => setState(() => _b = b);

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
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                tile('bd-aurora', 'Moving colours', Icons.blur_on_rounded, _b.kind == BackdropKind.aurora, () => _use(_b.copyWith(kind: BackdropKind.aurora))),
                tile('bd-plain', 'Dark', Icons.dark_mode_rounded, _b.kind == BackdropKind.plain, () => _use(_b.copyWith(kind: BackdropKind.plain))),
                for (final (path, name) in StageBackdrop.presets)
                  tile('bd-${name.toLowerCase()}', name, Icons.image_rounded, _b.kind == BackdropKind.asset && _b.path == path,
                      () => _use(_b.copyWith(kind: BackdropKind.asset, path: path))),
                if (widget.pickFile != null) ...[
                  tile('bd-picture', _b.kind == BackdropKind.picture ? 'My picture (change)' : 'My picture…', Icons.photo_rounded, _b.kind == BackdropKind.picture, () async {
                    final path = await widget.pickFile!(StageBackdrop.pictureExtensions, 'Choose a picture');
                    if (path != null) _use(_b.copyWith(kind: BackdropKind.picture, path: path));
                  }),
                  tile('bd-video', _b.kind == BackdropKind.video ? 'My video (change)' : 'My video…', Icons.movie_rounded, _b.kind == BackdropKind.video, () async {
                    final path = await widget.pickFile!(StageBackdrop.videoExtensions, 'Choose a video');
                    if (path != null) _use(_b.copyWith(kind: BackdropKind.video, path: path));
                  }),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Text('How dark', style: theme.textTheme.labelLarge),
            Slider(
              key: const Key('bd-dim'),
              value: _b.dim,
              max: 0.9,
              onChanged: (v) => _use(_b.copyWith(dim: v)),
            ),
            Text('A darker background makes the words easier to read on a bright picture or video.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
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
