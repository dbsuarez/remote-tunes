/// What plays sound in the browser for the studio. The player talks to this small interface so it can be tried in a
/// test; the real one is `just_audio`, which plays through the browser's audio element (the songs are read from their
/// public links, so no key is needed to listen).
library;

import 'dart:async';

import 'package:just_audio/just_audio.dart';

abstract class BrowserAudio {
  /// Loads [url] (and starts nothing).
  Future<void> setSource(String url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);

  /// Where the song is, about every fifth of a second while it plays.
  Stream<Duration> get position;

  /// How long the loaded song is (null: not known yet).
  Stream<Duration?> get duration;

  /// Whether it is playing.
  Stream<bool> get playing;

  /// Fires once each time a song plays to its end.
  Stream<void> get completed;

  /// A problem with the song that was loaded (it cannot be reached or played).
  Stream<String> get problems;

  Future<void> dispose();
}

class JustAudioBrowser implements BrowserAudio {
  JustAudioBrowser() : _player = AudioPlayer() {
    _sub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed && !_ended) {
        _ended = true;
        // Only the real end of a song counts: a song that is just loaded (or was just stopped) may report "completed" for a
        // moment, which must not move on to the next song.
        final length = _player.duration;
        final at = _player.position;
        if (_ready && length != null && length > Duration.zero && at >= length - const Duration(milliseconds: 1500)) _done.add(null);
      } else if (s.processingState != ProcessingState.completed) {
        _ended = false;
      }
    });
  }

  final AudioPlayer _player;
  final _done = StreamController<void>.broadcast();
  final _bad = StreamController<String>.broadcast();
  StreamSubscription<PlayerState>? _sub;
  bool _ended = false;

  /// The song named last is loaded and may be listened to.
  bool _ready = false;

  @override
  Future<void> setSource(String url) async {
    _ended = false;
    _ready = false;
    try {
      // The song before is stopped first, so the new one starts from a known state (not "still playing").
      try {
        await _player.stop();
      } catch (_) {}
      await _player.setUrl(url);
      _ready = true;
    } catch (e) {
      _bad.add('That song could not be played. Check the public address of your bucket and its CORS settings.');
    }
  }

  @override
  Future<void> play() async {
    try {
      // Completes when the song ends, so it is not waited for.
      unawaited(_player.play());
    } catch (_) {}
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration to) => _player.seek(to);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed.clamp(0.25, 4.0));

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<Duration?> get duration => _player.durationStream;

  @override
  Stream<bool> get playing => _player.playingStream;

  @override
  Stream<void> get completed => _done.stream;

  @override
  Stream<String> get problems => _bad.stream;

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _done.close();
    await _bad.close();
    await _player.dispose();
  }
}
