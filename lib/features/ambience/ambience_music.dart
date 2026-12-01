import '../player/playback_engine.dart';
import 'ambience_controller.dart';
import 'ambience_models.dart';

/// This phone's player, offered to ambience as a layer.
class PlayerAmbienceMusic implements AmbienceMusicLink {
  PlayerAmbienceMusic(this.engine);

  final PlaybackEngine engine;

  @override
  AmbienceMusic get now {
    final s = engine.state;
    return AmbienceMusic(title: s.title, artist: s.artist, playing: s.isPlaying, volume: s.volume, songId: s.songId);
  }

  @override
  Future<void> play() => engine.play();

  @override
  Future<void> pause() => engine.pause();

  @override
  Future<void> setVolume(double volume) => engine.setVolume(volume);
}
