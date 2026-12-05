/// Casting this phone's music to a TV: the phone stays the brain (the queue, the buttons, the position); the TV is told which song
/// to play and where it is, fetches it from [CastFileServer] and plays it. The phone's own speaker is made silent meanwhile.
/// See docs/26_TV_MODE.md.
library;

import 'dart:async';

import '../../core/protocol/protocol.dart';
import '../player/queue_aware_engine.dart';
import '../karaoke/stage_lyrics.dart';
import '../player/queue/playable_song.dart';
import '../player/server/player_library.dart';
import 'cast_file_server.dart';
import 'tv_link.dart';
import 'tv_protocol.dart';

class TvCastController {
  TvCastController({required this.engine, required this.server, required this.link, required this.library, this.resendEvery = const Duration(seconds: 4)});

  final QueueAwareEngine engine;
  final CastFileServer server;
  final TvLink link;

  /// Where the words of a song come from.
  final PlayerLibrary library;
  final Duration resendEvery;

  StreamSubscription<PlaybackState>? _states;
  StreamSubscription<Map<String, Object?>>? _asks;
  Timer? _timer;
  bool _on = false;
  String? _songKey;
  String? _readyKey;
  bool _playing = false;

  // Where the song was last told to the TV, and when: the position it should be at now, to see a jump.
  int _refMs = 0;
  DateTime _refAt = DateTime.now();

  bool get isOn => _on;

  /// The TV's name.
  String get tv => link.tv;

  Future<void> start() async {
    if (_on) return;
    _on = true;
    await server.start();
    await engine.setSilent(true);
    _states = engine.states.listen(_changed);
    _asks = link.messages.listen(_asked);
    _timer = Timer.periodic(resendEvery, (_) => _resend());
    unawaited(link.lost.then((_) => stop()));
    _changed(engine.state);
  }

  int _expectedMs() => _refMs + (_playing ? DateTime.now().difference(_refAt).inMilliseconds : 0);

  /// How the TV gets [song]: a file of this phone from this phone's server, an internet or cloud song from its own address.
  Map<String, Object?> _where(PlayableSong song) => song.isUrl
      ? {'url': song.url}
      : {'path': '/cast/audio/${song.id}', 'port': server.port, 'key': server.key};

  /// What is told to know a song by: its address, or its library number.
  String _keyOf(PlayableSong song) => song.isUrl ? song.url! : 'lib:${song.id}';

  void _changed(PlaybackState s) {
    if (!_on) return;
    final song = engine.currentSong;
    if (song == null || (!song.isUrl && song.id <= 0)) {
      // Nothing the TV could fetch (a file opened from another app).
      if (_songKey != null) link.send(TvTo.castStop);
      _songKey = null;
      return;
    }
    final ms = s.positionSeconds * 1000;
    final key = _keyOf(song);
    if (key != _songKey) {
      _songKey = key;
      _playing = s.isPlaying;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.cast, {
        ..._where(song),
        'title': s.title,
        'artist': s.artist,
        if (song.isUrl) 'artUrl': song.imageUrl else 'art': '/cast/art/${song.id}',
        'durationMs': s.durationSeconds * 1000,
        'positionMs': ms,
        'playing': s.isPlaying,
      });
      unawaited(_sendLyrics(song, key, s.durationSeconds));
      _sendNext();
      return;
    }
    final jumped = (ms - _expectedMs()).abs() > 2500;
    if (s.isPlaying != _playing || jumped) {
      _playing = s.isPlaying;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.castState, {'positionMs': ms, 'playing': s.isPlaying});
    }
    _sendNext();
  }

  /// The words of a library song, for the TV to show big (internet songs have none to look up).
  Future<void> _sendLyrics(PlayableSong song, String key, int durationSeconds) async {
    if (song.isUrl) return;
    try {
      final found = stageLinesOf(await library.lyrics(song.id), durationSeconds);
      if (!_on || _songKey != key || found.lines.isEmpty) return;
      link.send(TvTo.castLyrics, {
        'timed': found.timed,
        'lines': [for (final l in found.lines) [l.startMs, l.text]],
      });
    } catch (_) {
      // No words: the TV shows the cover.
    }
  }

  /// The song that follows is got ready on the TV, so the change is quick.
  void _sendNext() {
    final next = engine.upcomingSong;
    if (next == null || (!next.isUrl && next.id <= 0)) return;
    final key = _keyOf(next);
    if (key == _readyKey) return;
    _readyKey = key;
    link.send(TvTo.castNext, _where(next));
  }

  /// Every few seconds the TV is told where the song is, so it does not drift away.
  void _resend() {
    if (!_on || _songKey == null) return;
    final s = engine.state;
    _playing = s.isPlaying;
    _refMs = s.positionSeconds * 1000;
    _refAt = DateTime.now();
    link.send(TvTo.castState, {'positionMs': _refMs, 'playing': s.isPlaying});
  }

  /// What was pressed on the TV's remote.
  void _asked(Map<String, Object?> m) {
    if (m['t'] != TvFrom.ask) return;
    final s = engine.state;
    switch (m['what']) {
      case 'toggle':
        unawaited(engine.toggle());
      case 'next':
        unawaited(engine.next());
      case 'previous':
        unawaited(engine.previous());
      case 'seekBack':
        unawaited(engine.seek((s.positionSeconds - 10).clamp(0, s.durationSeconds)));
      case 'seekForward':
        unawaited(engine.seek((s.positionSeconds + 10).clamp(0, s.durationSeconds)));
    }
  }

  /// The music comes back to this phone's speaker.
  Future<void> stop() async {
    if (!_on) return;
    _on = false;
    _timer?.cancel();
    await _states?.cancel();
    await _asks?.cancel();
    if (!link.isLost) link.send(TvTo.castStop);
    try {
      await engine.setSilent(false);
    } catch (_) {}
    await server.stop();
    await link.release();
  }
}
