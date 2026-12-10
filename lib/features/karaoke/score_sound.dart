/// The sound played while the score shows after a song (RemoteTunes/Score: `.mp3`, `.wav`, `.ogg`, `.m4a`). By default the first one
/// (by name) plays; Karaoke settings can pick another, or none.
library;

import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const defaultScoreFolder = '/storage/emulated/0/RemoteTunes/Score';

/// Where the sounds are (tests point it at a temp folder).
String scoreFolder = defaultScoreFolder;

/// What the owner chose: missing or empty is the first sound, [scoreSoundNone] is silence, anything else is a file name of the folder.
const karaokeScoreSoundKey = 'karaoke_score_sound';
const scoreSoundNone = 'none';

const _extensions = ['mp3', 'wav', 'ogg', 'm4a'];

/// The sounds in [folder], by name (empty when there is no such folder).
List<String> scoreSoundFiles([String? where]) {
  final folder = where ?? scoreFolder;
  final dir = Directory(folder);
  if (!dir.existsSync()) return const [];
  try {
    final names = [
      for (final e in dir.listSync(followLinks: false))
        if (e is File && _extensions.contains(e.path.split('.').last.toLowerCase())) e.uri.pathSegments.last,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  } on FileSystemException {
    return const [];
  }
}

Future<String> chosenScoreSound() async {
  try {
    return (await SharedPreferences.getInstance()).getString(karaokeScoreSoundKey) ?? '';
  } catch (_) {
    return '';
  }
}

Future<void> chooseScoreSound(String choice) async {
  try {
    await (await SharedPreferences.getInstance()).setString(karaokeScoreSoundKey, choice);
  } catch (_) {}
}

/// The file to play for [choice]: the one named, else the first; null for silence or when there are none.
String? scoreSoundPath(String choice, {String? where}) {
  final folder = where ?? scoreFolder;
  if (choice == scoreSoundNone) return null;
  final files = scoreSoundFiles(folder);
  if (files.isEmpty) return null;
  final name = files.contains(choice) ? choice : files.first;
  return '$folder/$name';
}

class ScoreSound {
  ScoreSound();

  AudioPlayer? _player;

  /// Plays the sound the owner chose.
  Future<void> play() async => playFile(scoreSoundPath(await chosenScoreSound()));

  Future<void> playFile(String? path) async {
    if (path == null) return;
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.setFilePath(path);
      unawaited(player.play());
    } catch (_) {
      // No sound is better than a score that does not show.
    }
  }

  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    final p = _player;
    _player = null;
    try {
      await p?.dispose();
    } catch (_) {}
  }
}
