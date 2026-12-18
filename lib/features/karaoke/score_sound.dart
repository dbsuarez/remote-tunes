/// The sounds played after a song: the one while the score shows (RemoteTunes/Score) and a cheer after a good score
/// (RemoteTunes/Applause); `.mp3`, `.wav`, `.ogg` or `.m4a`. By default the first file (by name) plays; Karaoke settings can pick another, or none.
library;

import 'party_rules.dart' show goodScoreFrom;
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const defaultScoreFolder = '/storage/emulated/0/RemoteTunes/Score';
const defaultCheerFolder = '/storage/emulated/0/RemoteTunes/Applause';

/// Where the sounds are (tests point these at a temp folder).
String scoreFolder = defaultScoreFolder;
String cheerFolder = defaultCheerFolder;

/// What the owner chose: missing or empty is the first sound, [scoreSoundNone] is silence, anything else is a file name of the folder.
const karaokeScoreSoundKey = 'karaoke_score_sound';
const karaokeCheerSoundKey = 'karaoke_cheer_sound';
const scoreSoundNone = 'none';

const _extensions = ['mp3', 'wav', 'ogg', 'm4a'];

/// A folder of sounds and the choice made in it.
class SoundFolder {
  const SoundFolder(this._folder, this.prefKey, {this.hints = const [], this.alsoIn});

  final String Function() _folder;
  final String prefKey;

  /// Not picked: a file whose name has one of these (in this order) comes before the first file, from this folder or else
  /// [alsoIn] (the sounds may all be kept in one folder).
  final List<String> hints;
  final String Function()? alsoIn;

  String get folder => _folder();

  /// The sounds in the folder, by name (empty when there is no such folder).
  List<String> files([String? where]) {
    final dir = Directory(where ?? folder);
    if (!dir.existsSync()) return const [];
    try {
      return [
        for (final e in dir.listSync(followLinks: false))
          if (e is File && _extensions.contains(e.path.split('.').last.toLowerCase())) e.uri.pathSegments.last,
      ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    } on FileSystemException {
      return const [];
    }
  }

  Future<String> chosen() async {
    try {
      return (await SharedPreferences.getInstance()).getString(prefKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> choose(String choice) async {
    try {
      await (await SharedPreferences.getInstance()).setString(prefKey, choice);
    } catch (_) {}
  }

  /// The file to play for [choice]: the one named, else the first; null for silence or when there are none.
  String? pathFor(String choice, {String? where}) {
    if (choice == scoreSoundNone) return null;
    final here = where ?? folder;
    final list = files(where);
    if (list.contains(choice)) return '$here/$choice';
    for (final dir in [here, if (where == null) ?alsoIn?.call()]) {
      final named = dir == here ? list : files(dir);
      for (final h in hints) {
        for (final f in named) {
          if (f.toLowerCase().contains(h)) return '$dir/$f';
        }
      }
    }
    return list.isEmpty ? null : '$here/${list.first}';
  }
}

/// The score sound: the drum roll under the spinning digits (a file named so, here or in the Applause folder).
final scoreSounds = SoundFolder(() => scoreFolder, karaokeScoreSoundKey, hints: const ['drum', 'roll'], alsoIn: () => cheerFolder);
final cheerSounds = SoundFolder(() => cheerFolder, karaokeCheerSoundKey);

List<String> scoreSoundFiles([String? where]) => scoreSounds.files(where);
Future<String> chosenScoreSound() => scoreSounds.chosen();
Future<void> chooseScoreSound(String choice) => scoreSounds.choose(choice);
String? scoreSoundPath(String choice, {String? where}) => scoreSounds.pathFor(choice, where: where);

/// The sound after the score, by how well it was sung, as on a karaoke machine: from the Applause folder. Each level takes the
/// file the owner picked for it, else the first whose name says it ([hints], in that order: "perfect100.mp3", "fanfare.mp3",
/// "applause.mp3", "clap.mp3", "tryagain.mp3"); 100 and 90 to 99 fall back to the level below when they have none.
enum CheerLevel {
  perfect('100', ['perfect', '100', 'victory', 'win']),
  top('90 to 99', ['fanfare', 'trumpet']),
  good('70 to 89', ['applause', 'cheer']),
  fair('60 to 69', ['clap', 'polite']),
  low('Under 60', ['try', 'trombone', 'wah', 'fail', 'boo']);

  const CheerLevel(this.label, this.hints);
  final String label;
  final List<String> hints;

  static CheerLevel of(int score) => score >= 100
      ? perfect
      : score >= 90
          ? top
          : score >= goodScoreFrom
              ? good
              : score >= 60
                  ? fair
                  : low;

  /// The owner's pick for this level (70 to 89 keeps the old "Cheer sound").
  SoundFolder get sounds => SoundFolder(() => cheerFolder, this == good ? karaokeCheerSoundKey : 'karaoke_cheer_$name');

  /// The file of the folder for [choice] (null: none). Not picked: the one its name says; 70 to 89 then the first file that is
  /// no other level's (as the cheer always was).
  String? pathFor(String choice, {String? where}) {
    if (choice == scoreSoundNone) return null;
    final folder = where ?? cheerFolder;
    final files = sounds.files(folder);
    if (files.contains(choice)) return '$folder/$choice';
    // By its name, here or else in the Score folder (the sounds may all be kept in one folder).
    for (final dir in [folder, if (where == null) scoreFolder]) {
      final named = dir == folder ? files : sounds.files(dir);
      for (final h in hints) {
        for (final f in named) {
          if (f.toLowerCase().contains(h)) return '$dir/$f';
        }
      }
    }
    if (this == good) {
      final others = [for (final l in values) if (l != good) ...l.hints];
      for (final f in files) {
        if (!others.any(f.toLowerCase().contains)) return '$folder/$f';
      }
    }
    return null;
  }
}

/// The sound after a score of [score] (null: none), by its level; 100 and 90 to 99 fall back to the level below.
Future<String?> cheerPathFor(int score) async {
  var level = CheerLevel.of(score);
  while (true) {
    final choice = await level.sounds.chosen();
    final path = level.pathFor(choice);
    if (path != null || choice == scoreSoundNone || level.index >= CheerLevel.good.index) return path;
    level = CheerLevel.values[level.index + 1];
  }
}

/// Plays the sound the owner chose from [source] (the score sound unless another folder is given), or what [pick] says.
class ScoreSound {
  ScoreSound({SoundFolder? source, this.pick}) : _source = source ?? scoreSounds;

  final SoundFolder _source;
  AudioPlayer? _player;

  /// Which file to play now (the sound after the score: by the score); null: [_source]'s choice.
  Future<String?> Function()? pick;

  Future<void> play() async => playFile(await path());

  /// The file it plays (null: none).
  Future<String?> path() async => pick != null ? pick!() : _source.pathFor(await _source.chosen());

  Future<void> playFile(String? path) async {
    if (path != null) await _start((p) => p.setFilePath(path));
  }

  /// Plays the sound at an address (a TV plays the phone's).
  Future<void> playUrl(String url) => _start((p) => p.setUrl(url));

  Future<void> _start(Future<void> Function(AudioPlayer player) open) async {
    try {
      // Without taking the sound over: the cheer asking for it would make Android pause the score sound (and the song's own
      // player keeps it anyway). The two short sounds play over each other.
      final player = _player ??= AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
      await player.stop();
      await open(player);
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

/// Sounds that may overlap (a TV plays the phone's score sound and then its cheer): each one takes a player that is free, so a new
/// sound never cuts off the one before. A few players at most; when all are busy the oldest is used again.
class SoundMixer {
  SoundMixer({this.most = 3, AudioPlayer Function()? player}) : _make = player ?? (() => AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false));

  final int most;
  final AudioPlayer Function() _make;
  final _players = <AudioPlayer>[];
  int _next = 0;

  Future<void> playUrl(String url) async {
    try {
      final free = _players.where((p) => !p.playing || p.processingState == ProcessingState.completed || p.processingState == ProcessingState.idle);
      final AudioPlayer player;
      if (free.isNotEmpty) {
        player = free.first;
      } else if (_players.length < most) {
        player = _make();
        _players.add(player);
      } else {
        player = _players[_next++ % _players.length];
      }
      await player.stop();
      await player.setUrl(url);
      unawaited(player.play());
    } catch (_) {
      // No sound is better than a party that stops.
    }
  }

  Future<void> stop() async {
    for (final p in _players) {
      try {
        await p.stop();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    final all = [..._players];
    _players.clear();
    for (final p in all) {
      try {
        await p.dispose();
      } catch (_) {}
    }
  }
}

/// Where a sound is loudest, in ms (the crash of a drum roll), or null if it cannot be told. Tests replace it.
Future<int?> Function(String path) loudestAt = (path) async {
  try {
    final found = await const MethodChannel('remotetunes/silence').invokeMapMethod<String, Object?>('loudest', {'path': path});
    return (found?['at'] as num?)?.toInt();
  } catch (_) {
    return null;
  }
};

const scoreSoundHitKey = 'score_sound_hit';

/// When the score sound hits (its crash), in ms: where the score stands with "With the drum roll". Found once per file and kept
/// (again only when the file changes); null with no score sound or when it cannot be told.
Future<int?> scoreSoundHitMs() async {
  try {
    final path = scoreSounds.pathFor(await scoreSounds.chosen());
    if (path == null) return null;
    final f = File(path).statSync();
    if (f.type != FileSystemEntityType.file) return null;
    final stamp = '$path|${f.modified.millisecondsSinceEpoch}|${f.size}';
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getString(scoreSoundHitKey);
    if (kept != null && kept.startsWith('$stamp|')) {
      final ms = int.tryParse(kept.substring(stamp.length + 1)) ?? -1;
      return ms < 0 ? null : ms;
    }
    final ms = await loudestAt(path);
    await prefs.setString(scoreSoundHitKey, '$stamp|${ms ?? -1}');
    return ms;
  } catch (_) {
    return null;
  }
}

