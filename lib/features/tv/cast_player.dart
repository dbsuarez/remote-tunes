/// What plays the music a phone casts to the TV: it opens the address the phone gives and plays it. A test passes its own.
library;

import 'package:just_audio/just_audio.dart';

abstract class CastPlayer {
  /// Opens [url] and plays it from [startMs] (or waits there, when [play] is false).
  Future<void> load(String url, {int startMs = 0, bool play = true});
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
  final _player = AudioPlayer();

  @override
  Future<void> load(String url, {int startMs = 0, bool play = true}) async {
    await _player.setUrl(url, initialPosition: Duration(milliseconds: startMs));
    if (play) {
      // Not awaited: it completes when the song ends.
      _player.play();
    }
  }

  @override
  Future<void> play() async {
    _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(int ms) => _player.seek(Duration(milliseconds: ms));

  @override
  Future<void> stop() => _player.stop();

  @override
  int get positionMs => _player.position.inMilliseconds;

  @override
  bool get playing => _player.playing;

  @override
  Future<void> dispose() => _player.dispose();
}
