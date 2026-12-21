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

  /// The song played to its end (a party's MP3: the next song comes).
  bool get completed;

  /// Plays at [value] of its sound (a party's MP3 in quiet hours).
  Future<void> setVolume(double value);

  /// The song could not be fetched any more (the phone was away): it makes no sound until it is fetched again with [reload].
  bool get broken;
  Future<void> reload({int startMs = 0, bool play = true});
  Future<void> dispose();
}

class JustAudioCastPlayer implements CastPlayer {
  JustAudioCastPlayer() {
    _watch(_player);
  }

  AudioPlayer _player = AudioPlayer();

  /// The song that is loaded, and whether it stopped coming.
  String? _url;
  bool _broken = false;

  void _watch(AudioPlayer p) => p.errorStream.listen((e) {
        if (identical(p, _player)) {
          _broken = _url != null;
          logProblem('playing the song', e);
        } else if (identical(p, _ready)) {
          _ready = null;
          _readyUrl = null;
          unawaited(p.dispose());
        }
      });

  @override
  bool get broken => _broken;

  @override
  Future<void> reload({int startMs = 0, bool play = true}) async {
    final url = _url;
    if (url == null) return;
    await _player.setUrl(url, initialPosition: Duration(milliseconds: startMs));
    // Another song may have been asked for meanwhile.
    if (_url != url) return;
    _broken = false;
    if (play) {
      unawaited(_player.play());
    } else {
      await _player.pause();
    }
  }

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
    _watch(next);
    _ready = next;
    _readyUrl = url;
  }

  @override
  Future<void> load(String url, {int startMs = 0, bool play = true}) async {
    _url = url;
    _broken = false;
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
      try {
        await _player.setUrl(url, initialPosition: Duration(milliseconds: startMs));
      } catch (_) {
        if (_url == url) _broken = true;
        rethrow;
      }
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
  bool get completed => _player.processingState == ProcessingState.completed;

  @override
  Future<void> setVolume(double value) => _player.setVolume(value);

  @override
  Future<void> seek(int ms) => _player.seek(Duration(milliseconds: ms));

  @override
  Future<void> stop() async {
    _url = null;
    _broken = false;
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
