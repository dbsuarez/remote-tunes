/// The spoken digits: with a song to pick, each number tapped on the keypad is said aloud (0.mp3 to 9.mp3 in
/// RemoteTunes/Vocal Numbers). Only a folder the owner filled makes a sound; without it the keypad is silent.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:just_audio/just_audio.dart';

const defaultVocalFolder = '/storage/emulated/0/RemoteTunes/Vocal Numbers';

class VoiceNumbers {
  VoiceNumbers({this.folder = defaultVocalFolder, @visibleForTesting Future<void> Function(String path)? playHere}) : _playHere = playHere;

  final String folder;
  AudioPlayer? _player;
  final Future<void> Function(String path)? _playHere;

  /// The digits still to be said, in the order they were typed: each is said to its end (one did cut off the one before, and
  /// fast typing lost numbers). At most [behind] wait; a typist further ahead loses the oldest, so the voice is never far
  /// behind the keys.
  final _queue = <(String path, Future<void> Function(String path)? via)>[];
  bool _saying = false;
  static const behind = 3;

  /// How long a digit said on another device (the TV) is given before the next: its end cannot be heard from here.
  static const viaGap = Duration(milliseconds: 650);

  static const _extensions = ['mp3', 'wav', 'ogg', 'm4a'];

  /// The file that says [digit] (null: there is none).
  String? fileFor(String digit) {
    for (final e in _extensions) {
      final f = File('$folder/$digit.$e');
      if (f.existsSync()) return f.path;
    }
    return null;
  }

  /// Says [digit] after the ones before it; [via] plays it elsewhere (the TV) instead of on this device.
  Future<void> speak(String digit, {Future<void> Function(String path)? via}) async {
    final path = fileFor(digit);
    if (path == null) return;
    _queue.add((path, via));
    while (_queue.length > behind) {
      _queue.removeAt(0);
    }
    if (_saying) return;
    _saying = true;
    try {
      while (_queue.isNotEmpty) {
        final (file, elsewhere) = _queue.removeAt(0);
        try {
          if (elsewhere != null) {
            await elsewhere(file);
            await Future<void>.delayed(viaGap);
          } else {
            await (_playHere ?? _play)(file);
          }
        } catch (_) {
          // No sound is better than a keypad that stops working.
        }
      }
    } finally {
      _saying = false;
    }
  }

  /// Plays [path] here, to its end (two seconds at most).
  Future<void> _play(String path) async {
    final player = _player ??= AudioPlayer();
    await player.stop();
    await player.setFilePath(path);
    unawaited(player.play());
    await player.processingStateStream.firstWhere((s) => s == ProcessingState.completed).timeout(const Duration(seconds: 2), onTimeout: () => ProcessingState.completed);
  }

  Future<void> dispose() async {
    final p = _player;
    _player = null;
    try {
      await p?.dispose();
    } catch (_) {}
  }
}
