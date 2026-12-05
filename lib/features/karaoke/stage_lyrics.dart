/// What every screen that shows [LyricStage] over a song of a session needs: the words as lines (timed, or spread over the song
/// when they have no times), and a position clock that fills in between the position reports (about one a second).
/// One copy for the sideways player and the web studio; the full-screen lyrics of Now Playing share the clock.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../../core/lyrics/lrc.dart';
import '../../core/protocol/library_models.dart';
import '../../core/session/playback_session.dart';
import 'lyric_stage.dart';

/// The lines of [l] for the stage. [timed] is false when the words had no times: the lines are then spread over the song
/// ([durationSeconds], or four seconds a line when it is not known), which is only a guess.
({List<StageLine> lines, bool timed}) stageLinesOf(RemoteLyrics l, int durationSeconds) {
  if (l.synced.isNotEmpty) {
    return (lines: [for (final x in parseLrc(l.synced)) if (x.text.isNotEmpty) StageLine.whole(x.ms, x.text)], timed: true);
  }
  if (l.plain.trim().isNotEmpty) {
    final rows = l.plain.split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final total = (durationSeconds > 0 ? durationSeconds : rows.length * 4) * 1000;
    return (lines: [for (var i = 0; i < rows.length; i++) StageLine.whole((total * i / rows.length).round(), rows[i])], timed: false);
  }
  return (lines: const [], timed: true);
}

/// A position in milliseconds that moves by itself between the reports of the song's position.
class StageClock {
  StageClock({Duration period = const Duration(milliseconds: 150)}) {
    _timer = Timer.periodic(period, (_) {
      position.value = _baseMs + (_playing ? DateTime.now().difference(_baseAt).inMilliseconds.clamp(0, 1500) : 0);
    });
  }

  final position = ValueNotifier<int>(0);
  Timer? _timer;
  int _baseMs = 0;
  DateTime _baseAt = DateTime.now();
  bool _playing = false;
  int _lastSecond = -1;

  /// A report: the song is at [seconds] and [playing]. Only a change moves the base.
  void report(int seconds, bool playing) {
    if (seconds == _lastSecond && playing == _playing) return;
    _lastSecond = seconds;
    _baseMs = seconds * 1000;
    _baseAt = DateTime.now();
    _playing = playing;
    position.value = _baseMs;
  }

  void dispose() {
    _timer?.cancel();
    position.dispose();
  }
}

/// Follows the song of a [PlaybackSession]: keeps the clock, and reads the words of each song once (when [follow] is told to).
class StageLyricsFollower extends ChangeNotifier {
  final clock = StageClock();
  List<StageLine> lines = const [];
  bool timed = true;
  bool loading = false;
  int? _for;
  bool _gone = false;

  ValueNotifier<int> get position => clock.position;

  /// Call on every build of the screen. [load] false: only the clock moves (the words are not wanted now).
  void follow(PlaybackSession s, {bool load = true}) {
    final p = s.state;
    clock.report(p.positionSeconds, p.isPlaying);
    final id = p.songId;
    if (load && id != null && id > 0 && id != _for && !loading) {
      // After this frame: it changes what is drawn.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_gone && !loading && id != _for) _load(s, id);
      });
    }
  }

  /// The words are read again the next time [follow] is asked to load (after they were switched off).
  void forget() => _for = null;

  Future<void> _load(PlaybackSession s, int id) async {
    _for = id;
    loading = true;
    lines = const [];
    notifyListeners();
    var found = (lines: <StageLine>[], timed: true);
    try {
      found = stageLinesOf(await s.lyrics(id), s.state.durationSeconds);
    } catch (_) {}
    if (_gone) return;
    lines = found.lines;
    timed = found.timed;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    clock.dispose();
    super.dispose();
  }
}
