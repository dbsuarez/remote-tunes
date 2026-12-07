import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/features/computer/computer_server.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';

/// Three songs (the third one's file is gone), one playlist, all with the same audio file and cover.
class FakeComputerLibrary implements PlayerLibrary {
  FakeComputerLibrary(this.audio);

  final File audio;

  static const all = [
    RemoteSong(id: 11, title: 'Alpha', artist: 'The Band', album: 'First', durationSeconds: 2, trackNumber: 1),
    RemoteSong(id: 12, title: 'Beta', artist: 'Other', album: 'Second', durationSeconds: 2),
    RemoteSong(id: 13, title: 'Gone', artist: 'Other', album: 'Second', available: false),
  ];

  static final cover = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhWpswQAAAABJRU5ErkJggg==');

  @override
  Future<LibraryPage<RemoteSong>> songs({String query = '', String? artist, String? album, String? view, int? playlistId, int? folderId, String? groupKind, String? groupValue, String? sort, int offset = 0, int limit = 50}) async {
    final list = playlistId == 7 ? [all[1], all[0]] : all;
    // One at a time, so the reading of page after page is tried.
    return LibraryPage(items: list.skip(offset).take(1).toList(), total: list.length, offset: offset);
  }

  @override
  Future<LibraryPage<RemotePlaylist>> playlists({String query = '', int offset = 0, int limit = 50}) async =>
      LibraryPage(items: offset == 0 ? const [RemotePlaylist(id: 7, name: 'My Mix', songCount: 2)] : const [], total: 1, offset: offset);

  @override
  bool isFavorite(int songId) => false;

  @override
  Future<List<PlayableSong>> playableByIds(List<int> ids) async => [for (final id in ids) song(id)];

  PlayableSong song(int id) {
    final s = all.firstWhere((s) => s.id == id);
    return PlayableSong(id: id, title: s.title, artist: s.artist, album: s.album, filePath: audio.path, durationSeconds: 200);
  }

  @override
  Future<File?> audioFileFor(int songId) async => songId == 11 || songId == 12 ? audio : null;

  @override
  Future<Uint8List?> artThumbnail(int songId, {int size = 96}) async => songId == 11 ? cover : null;

  @override
  Future<RemoteLyrics> lyrics(int songId) async => const RemoteLyrics(found: true, plain: 'la la', source: 'the phone');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MapWebFiles implements WebFiles {
  MapWebFiles(this.files);

  final Map<String, String> files;

  @override
  Future<Uint8List?> read(String path) async => files[path] == null ? null : utf8.encode(files[path]!);
}
