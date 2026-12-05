/// Casting this phone's music to a TV: the phone stays the brain (the queue, the buttons, the position); the TV is told which song
/// to play and where it is, fetches it from [CastFileServer] and plays it. The phone's own speaker is made silent meanwhile.
/// See docs/26_TV_MODE.md.
library;

import 'dart:async';

import '../../core/protocol/protocol.dart';
import '../player/queue_aware_engine.dart';
import 'cast_file_server.dart';
import 'tv_link.dart';
import 'tv_protocol.dart';

class TvCastController {
  TvCastController({required this.engine, required this.server, required this.link, this.resendEvery = const Duration(seconds: 4)});

  final QueueAwareEngine engine;
  final CastFileServer server;
  final TvLink link;
  final Duration resendEvery;

  StreamSubscription<PlaybackState>? _states;
  StreamSubscription<Map<String, Object?>>? _asks;
  Timer? _timer;
  bool _on = false;
  int? _songId;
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

  void _changed(PlaybackState s) {
    if (!_on) return;
    final id = s.songId;
    if (id == null || id <= 0) {
      // Not a song of this phone's library (a link): there is nothing for the TV to fetch.
      if (_songId != null) link.send(TvTo.castStop);
      _songId = null;
      return;
    }
    final ms = s.positionSeconds * 1000;
    if (id != _songId) {
      _songId = id;
      _playing = s.isPlaying;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.cast, {
        'path': '/cast/audio/$id',
        'port': server.port,
        'key': server.key,
        'title': s.title,
        'artist': s.artist,
        'art': '/cast/art/$id',
        'durationMs': s.durationSeconds * 1000,
        'positionMs': ms,
        'playing': s.isPlaying,
      });
      return;
    }
    final jumped = (ms - _expectedMs()).abs() > 2500;
    if (s.isPlaying != _playing || jumped) {
      _playing = s.isPlaying;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.castState, {'positionMs': ms, 'playing': s.isPlaying});
    }
  }

  /// Every few seconds the TV is told where the song is, so it does not drift away.
  void _resend() {
    if (!_on || _songId == null) return;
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
