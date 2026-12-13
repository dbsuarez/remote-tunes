/// The sounds played after a song: the one while the score shows (RemoteTunes/Score) and a cheer after a good score
/// (RemoteTunes/Applause); `.mp3`, `.wav`, `.ogg` or `.m4a`. By default the first file (by name) plays; Karaoke settings can pick another, or none.
library;

import 'dart:async';
import 'dart:io';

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
  const SoundFolder(this._folder, this.prefKey);

  final String Function() _folder;
  final String prefKey;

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
    final list = files(where);
    if (list.isEmpty) return null;
    return '${where ?? folder}/${list.contains(choice) ? choice : list.first}';
  }
}

final scoreSounds = SoundFolder(() => scoreFolder, karaokeScoreSoundKey);
final cheerSounds = SoundFolder(() => cheerFolder, karaokeCheerSoundKey);

List<String> scoreSoundFiles([String? where]) => scoreSounds.files(where);
Future<String> chosenScoreSound() => scoreSounds.chosen();
Future<void> chooseScoreSound(String choice) => scoreSounds.choose(choice);
String? scoreSoundPath(String choice, {String? where}) => scoreSounds.pathFor(choice, where: where);

/// Plays the sound the owner chose from [source] (the score sound unless another folder is given).
class ScoreSound {
  ScoreSound({SoundFolder? source}) : _source = source ?? scoreSounds;

  final SoundFolder _source;
  AudioPlayer? _player;

  Future<void> play() async => playFile(await path());

  /// The file it plays (null: none).
  Future<String?> path() async => _source.pathFor(await _source.chosen());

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
