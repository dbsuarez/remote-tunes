import 'dart:async';

import '../player/audio/player_audio_handler.dart';
import '../player/playback_engine.dart';
import 'ambience_controller.dart';

/// What the notification says under "RemoteTunes Ambience".
String ambienceSubtitle(AmbienceController ambience) {
  final s = ambience.state;
  final count = s.active.length;
  final left = s.secondsLeft;
  return [
    s.mixName ?? '$count sound${count == 1 ? '' : 's'}',
    if (!s.playing) 'paused' else if (left != null) '${(left / 60).ceil()} min left',
  ].join(' · ');
}

/// Joins ambience to the rest of the Player: music started elsewhere stops it, and while it plays (or is
/// paused) the notification and headset buttons are its own, except while a song plays along with it. Returns a function that undoes this.
void Function() connectAmbience(AmbienceController ambience, PlaybackEngine music, RemoteTunesAudioHandler? handler,
    {String Function()? name}) {
  var wasPlaying = music.state.isPlaying;
  final sub = music.states.listen((s) {
    // Only the moments music begins and stops.
    if (s.isPlaying && !wasPlaying) unawaited(ambience.musicStarted());
    if (!s.isPlaying && wasPlaying) unawaited(ambience.musicStopped());
    wasPlaying = s.isPlaying;
    ambience.musicChanged();
  });

  String? shown;
  void show() {
    if (handler == null) return;
    final title = 'RemoteTunes ${name?.call() ?? 'Ambience'}';
    final next = ambience.holding && !ambience.layered ? '$title|${ambience.state.playing}|${ambienceSubtitle(ambience)}' : null;
    if (next == shown) return;
    shown = next;
    handler.ambience = next == null
        ? null
        : AmbienceNotice(
            title: title,
            subtitle: ambienceSubtitle(ambience),
            playing: ambience.state.playing,
            play: ambience.play,
            pause: ambience.pause,
            stop: ambience.stop,
          );
  }

  ambience.addListener(show);
  return () {
    sub.cancel();
    ambience.removeListener(show);
  };
}
