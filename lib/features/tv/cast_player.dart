/// What plays the music a phone casts to the TV: it opens the address the phone gives and plays it. A test passes its own.
library;

import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'tv_log.dart';

abstract class CastPlayer {
  /// Opens [url] and plays it from [startMs] (or waits there, when [play] is false).
  Future<void> load(String url, {int startMs = 0, bool play = true});

  /// Gets [url] ready, so that a [load] of it right after starts at once.
  Future<void> preload(String url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(int ms);
  Future<void> stop();

  /// Where the song is now, and whether it is playing.
  int get positionMs;
  bool get playing;
  Future<void> dispose();
}

class JustAudioCastPlayer implements CastPlayer {
  AudioPlayer _player = AudioPlayer();

  // The song that is ready behind the one playing.
  AudioPlayer? _ready;
  String? _readyUrl;

  @override
  Future<void> preload(String url) async {
    if (_readyUrl == url) return;
    final old = _ready;
    _ready = null;
    _readyUrl = null;
    if (old != null) unawaited(old.dispose());
    final next = AudioPlayer();
    try {
      await next.setUrl(url);
    } catch (e) {
      logProblem('getting the next song ready', e);
      unawaited(next.dispose());
      return;
    }
    _ready = next;
    _readyUrl = url;
  }

  @override
  Future<void> load(String url, {int startMs = 0, bool play = true}) async {
    final ready = _ready;
    if (ready != null && _readyUrl == url) {
      // The song was got ready: it takes over at once.
      final old = _player;
      _player = ready;
      _ready = null;
      _readyUrl = null;
      unawaited(old.stop().then((_) => old.dispose()));
      if (startMs > 0) await _player.seek(Duration(milliseconds: startMs));
    } else {
      await _player.setUrl(url, initialPosition: Duration(milliseconds: startMs));
    }
    if (play) {
      // Not awaited: it completes when the song ends.
      unawaited(_player.play());
    }
  }

  @override
  Future<void> play() async {
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(int ms) => _player.seek(Duration(milliseconds: ms));

  @override
  Future<void> stop() async {
    await _player.stop();
    final r = _ready;
    _ready = null;
    _readyUrl = null;
    if (r != null) unawaited(r.dispose());
  }

  @override
  int get positionMs => _player.position.inMilliseconds;

  @override
  bool get playing => _player.playing;

  @override
  Future<void> dispose() async {
    await _ready?.dispose();
    await _player.dispose();
  }
}
