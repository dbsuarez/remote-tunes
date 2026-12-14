/// The cheer, applause and boo guests play from their page while someone sings. The app has its own; a file in
/// RemoteTunes/Guest sounds named cheer, applause or boo (.mp3, .wav, .ogg or .m4a) is played instead.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../tv/tv_copy.dart' show remoteTunesRoot;
import 'score_sound.dart' show SoundMixer;

const guestSoundsFolder = '$remoteTunesRoot/Guest sounds';

class GuestSounds {
  GuestSounds({this.folder = guestSoundsFolder, Future<Directory> Function()? temp, Future<ByteData> Function(String key)? asset})
      : _temp = temp ?? getTemporaryDirectory,
        _asset = asset ?? rootBundle.load;

  /// Where the owner's own sounds are.
  final String folder;
  final Future<Directory> Function() _temp;
  final Future<ByteData> Function(String key) _asset;

  static const _extensions = ['mp3', 'wav', 'ogg', 'm4a'];
  final Map<String, String> _copied = {};
  SoundMixer? _mixer;

  /// The file to play for [sound] (null: none).
  Future<String?> fileFor(String sound) async {
    for (final e in _extensions) {
      final own = File('$folder/$sound.$e');
      try {
        if (await own.exists()) return own.path;
      } catch (_) {}
    }
    if (_copied[sound] case final path?) return path;
    try {
      // A TV and the player need a file: the app's own sound is copied out of the app once a run.
      final data = await _asset('assets/party_sounds/$sound.mp3');
      final file = File('${(await _temp()).path}/guest_$sound.mp3');
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      return _copied[sound] = file.path;
    } catch (_) {
      return null;
    }
  }

  /// Plays the file on this phone, over the song (a few may overlap).
  Future<void> playHere(String path) => (_mixer ??= SoundMixer()).playUrl(Uri.file(path).toString());

  Future<void> dispose() async => _mixer?.stop();
}
