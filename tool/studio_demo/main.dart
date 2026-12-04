// A look at the web studio with made-up songs, for trying the layout in a browser without a phone:
//   fvm flutter run -d web-server -t tool/studio_demo/main.dart --web-port 8099
import 'package:flutter/material.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/core/session/playback_session.dart';
import 'package:remote_tunes/core/theme/app_theme.dart';
import 'package:remote_tunes/features/music/music_source.dart';
import 'package:remote_tunes/web/studio/studio_shell.dart';

class _Source implements MusicSource {
  final all = [
    for (var i = 1; i <= 60; i++)
      RemoteSong(id: i, title: 'Song number $i', artist: ['The Band', 'Solo Act', 'Night Owls'][i % 3], album: ['First Album', 'Other Album'][i % 2], durationSeconds: 150 + i * 3),
  ];

  @override
  Future<LibraryPage<RemoteSong>> songs({
    String query = '',
    String? artist,
    String? album,
    String? view,
    int? playlistId,
    int? folderId,
    String? groupKind,
    String? groupValue,
    String? sort,
    int offset = 0,
    int limit = 50,
  }) async {
    var list = all.where((s) => query.isEmpty || s.title.toLowerCase().contains(query.toLowerCase())).toList();
    if (artist != null) list = list.where((s) => s.artist == artist).toList();
    if (album != null) list = list.where((s) => s.album == album).toList();
    return LibraryPage(items: list, total: list.length, offset: 0, totalSeconds: list.fold(0, (a, s) => a + s.durationSeconds));
  }

  @override
  Future<LibraryPage<RemotePlaylist>> playlists({String query = '', int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemotePlaylist(id: 1, name: 'My everyday songs', songCount: 40), RemotePlaylist(id: 2, name: 'Road trip', songCount: 12)], total: 2, offset: 0);

  @override
  Future<LibraryPage<RemoteArtist>> artists({String query = '', int offset = 0, int limit = 50}) async => const LibraryPage(
      items: [RemoteArtist(name: 'The Band', songCount: 20, albumCount: 2), RemoteArtist(name: 'Solo Act', songCount: 20, albumCount: 2), RemoteArtist(name: 'Night Owls', songCount: 20, albumCount: 2)],
      total: 3,
      offset: 0);

  @override
  Future<LibraryPage<RemoteAlbum>> albums({String query = '', String? artist, int offset = 0, int limit = 50}) async => const LibraryPage(
      items: [RemoteAlbum(name: 'First Album', artist: 'The Band', songCount: 30), RemoteAlbum(name: 'Other Album', artist: 'Solo Act', songCount: 30)], total: 2, offset: 0);

  @override
  Future<void> playSongs(List<int> songIds, {int? startSongId, bool keepQueue = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements PlaybackSession {
  @override
  PlaybackState state = const PlaybackState(title: 'Song number 4', artist: 'Solo Act', songId: 4, isPlaying: true, positionSeconds: 21, durationSeconds: 166, queueLength: 60);
  @override
  final MusicSource source = _Source();
  @override
  bool get enabled => true;
  @override
  bool get isRemote => true;
  @override
  Future<void> toggle() async {}
  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> seek(int seconds) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setShuffle(bool enabled) async {}
  @override
  Future<void> setRepeat(RepeatMode mode) async {}
  @override
  Future<void> setSleepTimer(int minutes, {bool finishSong = false}) async {}
  @override
  Future<void> setFavorite(int songId, bool favorite) async {}
  @override
  Future<RemoteLyrics> lyrics(int songId) async => const RemoteLyrics(found: true, synced: '[00:00.00] Old pirates, yes, they rob I\n[00:30.00] Sold I to the merchant ships\n[01:00.00] Minutes after they took I');
  @override
  Widget art(int? songId, {required double size, double? radius}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Colors.primaries[(songId ?? 0) % Colors.primaries.length].shade700, borderRadius: BorderRadius.circular(radius ?? 0)),
        child: Icon(Icons.music_note_rounded, size: size * 0.4, color: Colors.white54),
      );
}

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: StudioShell(session: _Session(), brand: 'RemoteTunes Web'),
    ));
