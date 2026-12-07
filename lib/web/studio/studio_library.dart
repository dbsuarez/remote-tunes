/// What the web studio shows of the library, through a [MusicSource] (the other phone's library, or later the cloud's): the
/// playlists, artists and albums on the left, and the songs of the one chosen in the middle.
library;

import 'package:flutter/foundation.dart';

import '../../core/protocol/library_models.dart';
import '../../features/music/music_source.dart';

enum LibraryTab { playlists, artists, albums }

/// How the table of songs is ordered: as the source gives them, or by a column.
enum SongSort { order, title, artist, album, length }

/// What is chosen on the left: all the songs, or one playlist, artist or album.
class StudioSelection {
  const StudioSelection._(this.kind, {this.playlist, this.artist, this.album});

  const StudioSelection.all() : this._(null);
  const StudioSelection.playlist(RemotePlaylist p) : this._(LibraryTab.playlists, playlist: p);
  const StudioSelection.artist(String name) : this._(LibraryTab.artists, artist: name);
  const StudioSelection.album(String name, [String? by]) : this._(LibraryTab.albums, album: name, artist: by);

  final LibraryTab? kind;
  final RemotePlaylist? playlist;
  final String? artist;
  final String? album;

  int? get id => playlist?.id;

  String get title => switch (kind) {
        null => 'All songs',
        LibraryTab.playlists => playlist?.name ?? '',
        LibraryTab.artists => artist ?? '',
        LibraryTab.albums => album ?? '',
      };

  String get label => switch (kind) {
        null => 'Library',
        LibraryTab.playlists => 'Playlist',
        LibraryTab.artists => 'Artist',
        LibraryTab.albums => 'Album',
      };

  bool same(StudioSelection o) => kind == o.kind && id == o.id && artist == o.artist && album == o.album;
}

class StudioLibrary extends ChangeNotifier {
  StudioLibrary(this.source);

  MusicSource source;

  /// The most songs fetched at once for a list.
  static const pageSize = 300;

  LibraryTab tab = LibraryTab.playlists;
  List<RemotePlaylist> playlists = const [];

  /// The first song of each playlist: its cover stands for the playlist.
  Map<int, int> playlistFirstSong = const {};
  List<RemoteArtist> artists = const [];
  List<RemoteAlbum> albums = const [];
  bool loadingLists = false;
  String? error;

  StudioSelection selection = const StudioSelection.all();
  List<RemoteSong> _songs = const [];
  SongSort sort = SongSort.order;
  bool ascending = true;

  /// The songs of the list, in the order the table shows them.
  List<RemoteSong> get songs {
    if (sort == SongSort.order) return _songs;
    int cmp(RemoteSong a, RemoteSong b) => switch (sort) {
          SongSort.title => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          SongSort.artist => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
          SongSort.album => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
          _ => a.durationSeconds.compareTo(b.durationSeconds),
        };
    final list = [..._songs]..sort(cmp);
    return ascending ? list : list.reversed.toList();
  }

  /// A tap on a column heading: that column, and the other way round on a second tap; a third goes back to the order given.
  void sortBy(SongSort by) {
    if (sort != by) {
      sort = by;
      ascending = true;
    } else if (ascending) {
      ascending = false;
    } else {
      sort = SongSort.order;
      ascending = true;
    }
    notifyListeners();
  }
  int total = 0;
  int totalSeconds = 0;
  bool loadingSongs = false;

  /// What the top search asked for (empty: none).
  String query = '';

  /// What the box over the left list asked for.
  String filter = '';

  bool _gone = false;
  int _token = 0;

  /// Fetches the lists on the left and the songs of the selection.
  Future<void> load() async {
    loadingLists = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        source.playlists(query: '', offset: 0, limit: 500),
        source.artists(query: '', offset: 0, limit: 1000),
        source.albums(query: '', offset: 0, limit: 1000),
      ]);
      playlists = (results[0] as LibraryPage<RemotePlaylist>).items;
      artists = (results[1] as LibraryPage<RemoteArtist>).items;
      albums = (results[2] as LibraryPage<RemoteAlbum>).items;
    } catch (e) {
      error = 'The library could not be read.';
    }
    loadingLists = false;
    if (!_gone) notifyListeners();
    await Future.wait([_loadSongs(), _loadFirstSongs()]);
  }

  Future<void> _loadFirstSongs() async {
    final found = <int, int>{};
    for (final p in playlists) {
      if (p.songCount <= 0) continue;
      try {
        final page = await source.songs(query: '', playlistId: p.id, offset: 0, limit: 1);
        if (page.items.isNotEmpty) found[p.id] = page.items.first.id;
      } catch (_) {
        // That playlist keeps the plain icon.
      }
    }
    playlistFirstSong = found;
    if (!_gone) notifyListeners();
  }

  void setTab(LibraryTab t) {
    tab = t;
    notifyListeners();
  }

  void setFilter(String f) {
    filter = f;
    notifyListeners();
  }

  Future<void> select(StudioSelection s) {
    selection = s;
    query = '';
    return _loadSongs();
  }

  /// The top search: the songs that match, in the middle panel.
  Future<void> search(String q) {
    query = q.trim();
    return _loadSongs();
  }

  Future<void> _loadSongs() async {
    final mine = ++_token;
    loadingSongs = true;
    notifyListeners();
    try {
      final page = await source.songs(
        query: query,
        artist: query.isEmpty && selection.kind == LibraryTab.artists ? selection.artist : null,
        album: query.isEmpty ? selection.album : null,
        playlistId: query.isEmpty ? selection.id : null,
        offset: 0,
        limit: pageSize,
      );
      if (mine != _token) return;
      _songs = page.items;
      total = page.total;
      totalSeconds = page.totalSeconds;
    } catch (_) {
      if (mine != _token) return;
      _songs = const [];
      total = 0;
      totalSeconds = 0;
      error = 'The songs could not be read.';
    }
    loadingSongs = false;
    if (!_gone) notifyListeners();
  }

  /// The next page of the songs, when the list is longer than what is shown.
  Future<void> loadMore() async {
    if (loadingSongs || _songs.length >= total) return;
    final mine = _token;
    loadingSongs = true;
    notifyListeners();
    try {
      final page = await source.songs(
        query: query,
        artist: query.isEmpty && selection.kind == LibraryTab.artists ? selection.artist : null,
        album: query.isEmpty ? selection.album : null,
        playlistId: query.isEmpty ? selection.id : null,
        offset: _songs.length,
        limit: pageSize,
      );
      if (mine == _token) _songs = [..._songs, ...page.items];
    } catch (_) {}
    loadingSongs = false;
    if (!_gone) notifyListeners();
  }

  /// Plays the shown songs, from [start] (or the first; with shuffle on, from any of them).
  Future<void> play({int? start}) async {
    if (songs.isEmpty) return;
    await source.playSongs([for (final s in songs) s.id], startSongId: start);
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
