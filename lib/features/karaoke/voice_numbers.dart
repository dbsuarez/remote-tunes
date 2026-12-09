/// The spoken digits: with a song to pick, each number tapped on the keypad is said aloud (0.mp3 to 9.mp3 in
/// RemoteTunes/Vocal Numbers). Only a folder the owner filled makes a sound; without it the keypad is silent.
library;

import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

const defaultVocalFolder = '/storage/emulated/0/RemoteTunes/Vocal Numbers';

class VoiceNumbers {
  VoiceNumbers({this.folder = defaultVocalFolder});

  final String folder;
  AudioPlayer? _player;

  static const _extensions = ['mp3', 'wav', 'ogg', 'm4a'];

  /// The file that says [digit] (null: there is none).
  String? fileFor(String digit) {
    for (final e in _extensions) {
      final f = File('$folder/$digit.$e');
      if (f.existsSync()) return f.path;
    }
    return null;
  }

  /// Says [digit] (the one before it is cut off).
  Future<void> speak(String digit) async {
    final path = fileFor(digit);
    if (path == null) return;
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.setFilePath(path);
      unawaited(player.play());
    } catch (_) {
      // No sound is better than a keypad that stops working.
    }
  }

  Future<void> dispose() async {
    final p = _player;
    _player = null;
    try {
      await p?.dispose();
    } catch (_) {}
  }
}
