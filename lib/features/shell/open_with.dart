import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/library_repository.dart' show unknownAlbum, unknownArtist;
import '../library/metadata_extractor.dart';
import '../player/queue/playable_song.dart';

/// Another app asked RemoteTunes to play an audio file ("Open with", or a tap in a file manager).
abstract class OpenWith {
  /// Calls [onOpened] with the path of the file (a copy kept by the app) the app was opened with, now
  /// or later.
  Future<void> listen(void Function(String path) onOpened);
}

class PhoneOpenWith implements OpenWith {
  static const _channel = MethodChannel('remotetunes/open_with');

  @override
  Future<void> listen(void Function(String path) onOpened) async {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'opened' && call.arguments is String) onOpened(call.arguments as String);
      });
      final first = await _channel.invokeMethod<String>('initial');
      if (first != null && first.isNotEmpty) onOpened(first);
    } catch (_) {
      // Nothing opens the app with a file here (not a phone).
    }
  }
}

final openWithProvider = Provider<OpenWith>((ref) => PhoneOpenWith());

/// The song to play for a file opened from another app. It is not added to the library: it plays once,
/// with the tags and cover the file holds, else its file name.
Future<PlayableSong> openedSong(String path, MetadataExtractor extractor) async {
  ExtractedMetadata tags;
  try {
    tags = await extractor.extract(path);
  } catch (_) {
    tags = const ExtractedMetadata();
  }
  final name = path.split(RegExp(r'[\/]')).last;
  final dot = name.lastIndexOf('.');
  final fallback = dot > 0 ? name.substring(0, dot) : name;
  String? art;
  final bytes = tags.artBytes;
  if (bytes != null) {
    try {
      art = '$path.cover';
      await File(art).writeAsBytes(bytes, flush: true);
    } catch (_) {
      art = null;
    }
  }
  return PlayableSong(
    id: 0,
    title: (tags.title?.trim().isNotEmpty ?? false) ? tags.title!.trim() : fallback,
    artist: tags.artist ?? unknownArtist,
    album: tags.album ?? unknownAlbum,
    filePath: path,
    durationSeconds: tags.durationSeconds ?? 0,
    trackNumber: tags.trackNumber,
    albumArtPath: art,
    replayGainDb: tags.replayGainDb,
    albumGainDb: tags.albumGainDb,
  );
}
