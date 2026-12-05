/// The full-screen lyrics of Now Playing in the new view: the same screen as karaoke (a background, the whole song scrolling or two
/// lines at the bottom, Fit and move), over the lyrics that the Now Playing card already has. A tap on a line jumps the song.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;

import '../karaoke/lyric_stage.dart';
import '../karaoke/stage_backdrop.dart';
import 'lyrics_view.dart' show LyricsController, LyricsTick;

class NowPlayingLyricsStage extends StatefulWidget {
  const NowPlayingLyricsStage({super.key, required this.controller, required this.tick, this.onSeek});

  final LyricsController controller;
  final ValueListenable<LyricsTick> tick;

  /// Called with a position in seconds when a line is tapped.
  final ValueChanged<int>? onSeek;

  @override
  State<NowPlayingLyricsStage> createState() => _NowPlayingLyricsStageState();
}

class _NowPlayingLyricsStageState extends State<NowPlayingLyricsStage> with StageBackdropHolder<NowPlayingLyricsStage> {
  @override
  bool get backdropForPlayer => true;

  final _ms = ValueNotifier<int>(0);
  Timer? _clock;
  int _baseMs = 0;
  DateTime _baseAt = DateTime.now();
  bool _playing = false;

  // The lines of the words, made again only when the lyrics are another.
  Object? _linesFor;
  List<StageLine> _lines = const [];
  bool _timed = true;

  @override
  void initState() {
    super.initState();
    // Full-screen lyrics follow the phone when it is turned, upright or sideways.
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    widget.tick.addListener(_onTick);
    _onTick();
    // The position comes about once a second: the clock fills in between.
    _clock = Timer.periodic(const Duration(milliseconds: 150), (_) {
      _ms.value = _baseMs + (_playing ? DateTime.now().difference(_baseAt).inMilliseconds.clamp(0, 1500) : 0);
    });
  }

  void _onTick() {
    final t = widget.tick.value;
    _baseMs = t.positionSeconds * 1000;
    _baseAt = DateTime.now();
    _playing = t.isPlaying;
    _ms.value = _baseMs;
  }

  @override
  void dispose() {
    widget.tick.removeListener(_onTick);
    _clock?.cancel();
    _ms.dispose();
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
              position: _ms,
              backdrop: backdrop,
              portrait: isUpright,
              onBackdrop: changeBackdrop,
              onBackdropSettings: reloadBackdrop,
              pickFile: backdropPickerFor(context),
              onClose: () => Navigator.of(context).maybePop(),
              onSeek: _timed ? widget.onSeek : null,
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
