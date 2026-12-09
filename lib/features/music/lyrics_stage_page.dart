/// The full-screen lyrics of Now Playing in the new view: the same screen as karaoke (a background, the whole song scrolling or two
/// lines at the bottom, Fit and move), over the lyrics that the Now Playing card already has. A tap on a line jumps the song.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;

import '../../core/screen_awake.dart';
import '../karaoke/lyric_stage.dart';
import '../karaoke/stage_backdrop.dart';
import '../karaoke/stage_lyrics.dart';
import 'lyrics_view.dart' show LyricsController, LyricsTick;

class NowPlayingLyricsStage extends StatefulWidget {
  const NowPlayingLyricsStage({super.key, required this.controller, required this.tick, this.onSeek, this.onToggle, this.onPrevious, this.onNext, this.cover, this.queuePanel});

  final LyricsController controller;
  final ValueListenable<LyricsTick> tick;

  /// Called with a position in seconds when a line is tapped.
  final ValueChanged<int>? onSeek;

  /// The buttons of the player (null: none shown).
  final VoidCallback? onToggle;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// The cover of the album, for the part of the full screen that shows it.
  final Widget? cover;

  /// The queue that slides in from the right (null: no button for it).
  final Widget Function(BuildContext context, VoidCallback close)? queuePanel;

  @override
  State<NowPlayingLyricsStage> createState() => _NowPlayingLyricsStageState();
}

class _NowPlayingLyricsStageState extends State<NowPlayingLyricsStage> with StageBackdropHolder<NowPlayingLyricsStage> {
  @override
  bool get backdropForPlayer => true;

  final _clock = StageClock();

  // The screen stays on while the words are shown (it is let go when this screen is left).
  final _awake = Completer<void>();

  // The lines of the words, made again only when the lyrics are another.
  Object? _linesFor;
  List<StageLine> _lines = const [];
  bool _timed = true;

  @override
  void initState() {
    super.initState();
    // Full-screen lyrics follow the phone when it is turned, upright or sideways.
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    unawaited(ScreenAwake.during(() => _awake.future));
    widget.tick.addListener(_onTick);
    _onTick();
  }

  void _onTick() {
    final t = widget.tick.value;
    _clock.report(t.positionSeconds, t.isPlaying);
  }

  @override
  void dispose() {
    widget.tick.removeListener(_onTick);
    _clock.dispose();
    if (!_awake.isCompleted) _awake.complete();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  /// The words as lines: timed ones as they are; ones with no times spread over the song, which is only a guess.
  void _build() {
    final c = widget.controller;
    final key = c.lyrics ?? c.lines;
    if (identical(key, _linesFor)) return;
    _linesFor = key;
    final timed = [for (final l in c.lines) if (l.text.isNotEmpty) StageLine.whole(l.ms, l.text)];
    if (timed.isNotEmpty) {
      _lines = timed;
      _timed = true;
      return;
    }
    final rows = (c.lyrics?.plain ?? '').split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    _lines = [for (var i = 0; i < rows.length; i++) StageLine.whole(i * 4000, rows[i])];
    _timed = rows.isEmpty;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: Listenable.merge([widget.controller, widget.tick]),
          builder: (context, _) {
            _build();
            final c = widget.controller;
            final t = widget.tick.value;
            final credit = c.lyrics?.source ?? '';
            return LyricStage(
              lines: _lines,
              position: _clock.position,
              backdrop: backdrop,
              portrait: isUpright,
              onBackdrop: changeBackdrop,
              onBackdropSettings: reloadBackdrop,
              pickFile: backdropPickerFor(context),
              onClose: () => Navigator.of(context).maybePop(),
              onSeek: _timed ? widget.onSeek : null,
              cover: widget.cover,
              songsLabel: 'Queue',
              songsPanel: widget.queuePanel,
              introTitle: t.title,
              introArtist: t.artist,
              transport: widget.onToggle == null
                  ? null
                  : ValueListenableBuilder<LyricsTick>(
                      valueListenable: widget.tick,
                      builder: (context, t, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(key: const Key('stage-previous'), tooltip: 'Previous', onPressed: widget.onPrevious, icon: const Icon(Icons.skip_previous_rounded)),
                          IconButton.filled(
                            key: const Key('stage-play'),
                            tooltip: t.isPlaying ? 'Pause' : 'Play',
                            onPressed: widget.onToggle,
                            icon: Icon(t.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                          ),
                          IconButton(key: const Key('stage-next'), tooltip: 'Next', onPressed: widget.onNext, icon: const Icon(Icons.skip_next_rounded)),
                        ],
                      ),
                    ),
              title: [
                if (t.title.isNotEmpty) t.title,
                if (t.artist.isNotEmpty) t.artist,
                if (!_timed && _lines.isNotEmpty) 'the words have no times, so they are only roughly in time',
                if (credit.isNotEmpty) 'Lyrics: $credit',
              ].join(' · '),
              emptyText: c.loading ? 'Looking for the words…' : (c.error != null ? "The lyrics couldn't be loaded." : 'No lyrics found for this song.'),
            );
          },
        ),
      );
}
