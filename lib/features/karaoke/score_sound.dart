/// The party's sounds: the drum roll under the spinning digits and one sound after the score for each level (100, 90 to 99,
/// 70 to 89, 60 to 69, under 60), as on a karaoke machine. Each is the app's own (built in), the owner's own file in
/// RemoteTunes/Sounds, or none: Karaoke settings > Party sounds. The built-in ones never leave the app as loose files (only a copy
/// in the app's own temp folder, for the player and a TV).
library;

import 'party_rules.dart' show goodScoreFrom;
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const defaultSoundsFolder = '/storage/emulated/0/RemoteTunes/Sounds';

/// Where the owner's own sounds are (tests point it at a temp folder).
String soundsFolder = defaultSoundsFolder;

/// A choice: empty (or missing) is the app's own sound, [scoreSoundNone] is silence, anything else a file of [soundsFolder]
/// (one that is gone: the app's own again).
const scoreSoundNone = 'none';
const soundBuiltIn = '';

const soundExtensions = ['mp3', 'wav', 'ogg', 'm4a'];

/// Where the score stands in the built-in drum roll: its crash (ms).
const builtInDrumHitMs = 4260;

enum PartySound {
  drumRoll('Drum roll', 'drumroll', 'karaoke_score_sound', 'While the digits spin; the score stands on its crash.'),
  perfect('100', 'perfect', 'karaoke_cheer_perfect', 'A perfect score.'),
  top('90 to 99', 'fanfare', 'karaoke_cheer_top', 'A fanfare.'),
  good('70 to 89', 'applause', 'karaoke_cheer_sound', 'Applause.'),
  fair('60 to 69', 'clap', 'karaoke_cheer_fair', 'A clap.'),
  low('Under 60', 'tryagain', 'karaoke_cheer_low', 'Try again.');

  const PartySound(this.label, this.asset, this.prefKey, this.what);
  final String label;

  /// Its built-in sound: assets/score_sounds/[asset].mp3.
  final String asset;
  final String prefKey;

  /// What the built-in one is.
  final String what;

  /// The sound after a score of [score].
  static PartySound after(int score) => score >= 100
      ? perfect
      : score >= 90
          ? top
          : score >= goodScoreFrom
              ? good
              : score >= 60
                  ? fair
                  : low;

  static const levels = [perfect, top, good, fair, low];

  /// The name a file picked for it gets in RemoteTunes/Sounds ("90 to 99.mp3").
  String ownName(String ext) => '$label.${ext.toLowerCase()}';

  /// (The old folders are tidied at the start, on the phone and the TV: see `sound_tidy.dart`.)
  Future<String> chosen() async {
    try {
      return (await SharedPreferences.getInstance()).getString(prefKey) ?? soundBuiltIn;
    } catch (_) {
      return soundBuiltIn;
    }
  }

  Future<void> choose(String choice) async {
    try {
      await (await SharedPreferences.getInstance()).setString(prefKey, choice);
    } catch (_) {}
  }

  /// The file of the owner's choice in RemoteTunes/Sounds (null: built-in or none).
  static String? ownFile(String choice) {
    if (choice == soundBuiltIn || choice == scoreSoundNone) return null;
    final f = File('$soundsFolder/$choice');
    try {
      return f.existsSync() ? f.path : null;
    } catch (_) {
      return null;
    }
  }

  /// The file to play now (null: none, or the built-in one cannot be had).
  Future<String?> path() async {
    final choice = await chosen();
    if (choice == scoreSoundNone) return null;
    return ownFile(choice) ?? builtInFile(this);
  }

  /// What it plays, in words: "Built-in", "None" or the file's name.
  static String labelOf(String choice) =>
      choice == scoreSoundNone ? 'None' : (ownFile(choice) == null ? 'Built-in' : choice);
}

/// The app's built-in sounds (tests replace these).
Future<ByteData> Function(String key) soundAsset = rootBundle.load;
Future<Directory> Function() soundTemp = getTemporaryDirectory;
final Map<PartySound, String> _copied = {};

/// The built-in sound as a file: copied once a run into the app's own temp folder (a player and a TV need a file).
Future<String?> builtInFile(PartySound s) async {
  if (_copied[s] case final path?) {
    if (File(path).existsSync()) return path;
  }
  try {
    final data = await soundAsset('assets/score_sounds/${s.asset}.mp3');
    final file = File('${(await soundTemp()).path}/party_${s.asset}.mp3');
    await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    return _copied[s] = file.path;
  } catch (_) {
    return null;
  }
}

/// The owner's own sounds in RemoteTunes/Sounds, by name.
List<String> ownSoundFiles() {
  final dir = Directory(soundsFolder);
  try {
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync(followLinks: false))
        if (e is File && soundExtensions.contains(e.path.split('.').last.toLowerCase())) e.uri.pathSegments.last,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  } on FileSystemException {
    return const [];
  }
}

/// A file picked from anywhere becomes [s]'s own: copied into RemoteTunes/Sounds under its name ("90 to 99.mp3"), or used where
/// it is when it is in that folder already. Returns the choice, or null if it could not be copied.
Future<String?> addOwnSound(PartySound s, String from) async {
  try {
    final src = File(from);
    if (src.parent.absolute.path == Directory(soundsFolder).absolute.path) return src.uri.pathSegments.last;
    await Directory(soundsFolder).create(recursive: true);
    final name = s.ownName(from.split('.').last);
    await src.copy('$soundsFolder/$name');
    return name;
  } catch (_) {
    return null;
  }
}

/// The sound after a score of [score] (null: none).
Future<String?> cheerPathFor(int score) => PartySound.after(score).path();

/// Plays a party sound: what [pick] says (the drum roll unless another is given).
class ScoreSound {
  ScoreSound({Future<String?> Function()? pick}) : pick = pick ?? PartySound.drumRoll.path;

  AudioPlayer? _player;

  /// Which file to play now.
  Future<String?> Function() pick;

  Future<void> play() async => playFile(await path());

  /// The file it plays (null: none).
  Future<String?> path() => pick();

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

/// A new drum roll: its crash is looked at again.
Future<void> forgetScoreSoundHit() async {
  try {
    await (await SharedPreferences.getInstance()).remove(scoreSoundHitKey);
  } catch (_) {}
}

/// When the drum roll hits (its crash), in ms: where the score stands with "With the drum roll". The built-in one is known; an
/// own file is looked at once and kept (again only when it changes); null with none or when it cannot be told.
Future<int?> scoreSoundHitMs() async {
  try {
    final choice = await PartySound.drumRoll.chosen();
    if (choice == scoreSoundNone) return null;
    final path = PartySound.ownFile(choice);
    if (path == null) return builtInDrumHitMs;
    final f = File(path).statSync();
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
