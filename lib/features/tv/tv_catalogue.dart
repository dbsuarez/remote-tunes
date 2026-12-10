/// What the phone shows a TV to choose from, and what it does when the TV chooses: the home screen's rows (Tube-oke lists, playlists,
/// recent and new songs), the answer to a search, and playing a card. The TV only shows and asks; the phone does the playing.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import '../youtube/youtube_lists.dart';
import '../../core/protocol/library_models.dart';
import 'cast_ports.dart';
import 'tv_protocol.dart';
import 'tv_log.dart';

/// The most videos of a Tube-oke list the TV is sent (the player takes 200).
const tvMostVideos = 200;

class TvCatalogue {
  TvCatalogue({required this.library, required this.engine, required this.server, required this.link, Future<SharedPreferences> Function()? prefs, Future<String?> Function()? bundled})
      : _prefs = prefs ?? SharedPreferences.getInstance,
        _bundled = bundled ?? bundledYtLists;

  final PlayerLibrary library;
  final QueueAwareEngine engine;
  final CastSource server;
  final CastLink link;
  final Future<SharedPreferences> Function() _prefs;
  final Future<String?> Function() _bundled;

  Future<List<YtList>> _lists() async => loadYtLists(await _prefs(), bundled: _bundled);

  Map<String, Object?> _song(RemoteSong s) => {'kind': 'song', 'id': s.id, 't': s.title, 'sub': s.artist, 'art': server.artAt(s.id)};

  Map<String, Object?> _yt(YtList l) => {'kind': 'yt', 'id': l.name, 't': l.name, 'sub': '${l.videos.length} videos'};

  /// The rows of the home screen; one with nothing in it is left out.
  Future<List<Map<String, Object?>>> home() async {
    final rows = <Map<String, Object?>>[];
    try {
      final lists = await _lists();
      if (lists.isNotEmpty) rows.add({'title': 'Tube-oke lists', 'cards': [for (final l in lists) _yt(l)]});
    } catch (e) {
      logProblem('Home: the Tube-oke lists', e);
    }
    try {
      final page = await library.playlists(query: '', offset: 0, limit: 30);
      final cards = <Map<String, Object?>>[];
      for (final p in page.items) {
        final first = await library.songs(playlistId: p.id, offset: 0, limit: 1);
        cards.add({
          'kind': 'playlist',
          'id': p.id,
          't': p.name,
          'sub': '${p.songCount} songs',
          if (first.items.isNotEmpty) 'art': server.artAt(first.items.first.id),
        });
      }
      if (cards.isNotEmpty) rows.add({'title': 'Your playlists', 'cards': cards});
    } catch (e) {
      logProblem('Home: the playlists', e);
    }
    for (final (view, title) in [(LibraryView.recent, 'Recently played'), (LibraryView.newest, 'New in your music')]) {
      try {
        final page = await library.songs(view: view, offset: 0, limit: 24, query: '');
        if (page.items.isNotEmpty) rows.add({'title': title, 'cards': [for (final s in page.items) _song(s)]});
      } catch (e) {
        logProblem('Home: the songs', e);
      }
    }
    return rows;
  }

  /// The cards that answer a search: Tube-oke lists by name, then songs of the library by title, artist or album.
  Future<List<Map<String, Object?>>> search(String q) async {
    final text = q.trim();
    if (text.isEmpty) return const [];
    final cards = <Map<String, Object?>>[];
    try {
      for (final l in await _lists()) {
        if (l.name.toLowerCase().contains(text.toLowerCase())) cards.add(_yt(l));
      }
    } catch (e) {
      logProblem('searching the lists', e);
    }
    try {
      final page = await library.songs(query: text, offset: 0, limit: 40);
      cards.addAll([for (final s in page.items) _song(s)]);
    } catch (e) {
      logProblem('searching the songs', e);
    }
    return cards;
  }

  /// How many cards a page of a list has.
  static const pageSize = 60;

  /// The most songs played at once from a list.
  static const mostSongs = 1000;

  Map<String, Object?> _group(String kind, String id, String title, String sub, {String? art}) => {'kind': kind, 'id': id, 't': title, 'sub': sub, if (art != null) 'art': art};

  Future<String?> _artOf(Future<LibraryPage<RemoteSong>> first) async {
    try {
      final page = await first;
      return page.items.isEmpty ? null : server.artAt(page.items.first.id);
    } catch (e) {
      logProblem('finding a cover', e);
      return null;
    }
  }

  /// A page of a list the TV browses: [kind] and [id] say which (see `cat` below), [offset] where the page starts. The cards are
  /// groups to go into (playlists, artists, albums, genres, years, folders) or songs; `total` is how many there are.
  Future<({int total, List<Map<String, Object?>> cards})> list(String kind, String id, int offset) async {
    if (kind == 'cat') {
      switch (id) {
        case 'playlists':
          final page = await library.playlists(query: '', offset: offset, limit: pageSize);
          return (
            total: page.total,
            cards: [
              for (final p in page.items) _group('playlist', '${p.id}', p.name, '${p.songCount} songs', art: await _artOf(library.songs(playlistId: p.id, offset: 0, limit: 1, query: ''))),
            ],
          );
        case 'artists':
          final page = await library.artists(query: '', offset: offset, limit: pageSize);
          return (total: page.total, cards: [for (final a in page.items) _group('artist', a.name, a.name, '${a.songCount} songs')]);
        case 'albums':
          final page = await library.albums(query: '', offset: offset, limit: pageSize);
          return (
            total: page.total,
            cards: [
              for (final a in page.items) _group('album', jsonEncode([a.artist, a.name]), a.name, a.artist, art: await _artOf(library.songs(album: a.name, artist: a.artist, offset: 0, limit: 1, query: ''))),
            ],
          );
        case 'genres' || 'years':
          final g = id == 'genres' ? GroupKind.genre : GroupKind.year;
          final page = await library.groups(kind: g, query: '', offset: offset, limit: pageSize);
          return (total: page.total, cards: [for (final x in page.items) _group('group', jsonEncode([g, x.name]), x.name, '${x.songCount} songs')]);
        case 'folders':
          final root = await library.folderRoot();
          if (root == null) return (total: 0, cards: const <Map<String, Object?>>[]);
          return _folder(root.id, offset);
      }
    }
    if (kind == 'folder') return _folder(int.parse(id), offset);
    final page = await _songs(kind, id, offset, pageSize);
    return (total: page.total, cards: [for (final s in page.items) _song(s)]);
  }

  /// A folder lists the folders inside it, then its own songs.
  Future<({int total, List<Map<String, Object?>> cards})> _folder(int id, int offset) async {
    final inside = (await library.folderChildren(parentId: id, query: '', offset: 0, limit: 500)).items;
    final own = await library.songs(folderId: id, offset: 0, limit: 1, query: '');
    final total = inside.length + own.total;
    final cards = <Map<String, Object?>>[];
    if (offset < inside.length) {
      for (final f in inside.skip(offset).take(pageSize)) {
        cards.add(_group('folder', '${f.id}', f.name, '${f.songCount} songs'));
      }
    }
    final room = pageSize - cards.length;
    if (room > 0 && own.total > 0) {
      final songs = await library.songs(folderId: id, offset: (offset - inside.length).clamp(0, own.total), limit: room, query: '');
      cards.addAll([for (final s in songs.items) _song(s)]);
    }
    return (total: total, cards: cards);
  }

  /// The songs of a list (a song list: a playlist, an artist, an album, a genre or year, a folder, favorites, recent, all).
  Future<LibraryPage<RemoteSong>> _songs(String kind, String id, int offset, int limit) {
    switch (kind) {
      case 'playlist':
        return library.songs(playlistId: int.parse(id), offset: offset, limit: limit, query: '');
      case 'artist':
        return library.songs(artist: id, offset: offset, limit: limit, query: '');
      case 'album':
        final [artist, name] = (jsonDecode(id) as List).cast<String>();
        return library.songs(album: name, artist: artist, offset: offset, limit: limit, query: '');
      case 'group':
        final [group, value] = (jsonDecode(id) as List).cast<String>();
        return library.songs(groupKind: group, groupValue: value, offset: offset, limit: limit, query: '');
      case 'folder':
        return library.songs(folderId: int.parse(id), offset: offset, limit: limit, query: '');
      case 'cat' when id == 'favorites':
        return library.songs(view: LibraryView.favorites, offset: offset, limit: limit, query: '');
      case 'cat' when id == 'recent':
        return library.songs(view: LibraryView.recent, offset: offset, limit: limit, query: '');
      default:
        return library.songs(offset: offset, limit: limit, query: '');
    }
  }

  /// Plays a whole list from [startId] (the first song when none), shuffled when asked.
  Future<void> playAll(String kind, String id, {int? startId, bool shuffle = false}) async {
    final page = await _songs(kind, id, 0, mostSongs);
    if (page.items.isEmpty) return;
    final songs = await library.playableByIds([for (final s in page.items) s.id]);
    if (songs.isEmpty) return;
    final at = startId == null ? 0 : songs.indexWhere((s) => s.id == startId).clamp(0, songs.length - 1);
    await engine.setShuffle(shuffle);
    await engine.playSongs(songs, startIndex: shuffle && startId == null ? null : at);
  }

  /// One song added to the queue, or right after the one that plays.
  Future<void> enqueue(int songId, {bool next = false}) async {
    final songs = await library.playableByIds([songId]);
    if (songs.isNotEmpty) await engine.enqueue(songs, playNext: next);
  }

  /// What the TV chose.
  Future<void> open(String kind, String id) async {
    switch (kind) {
      case 'song':
        final songs = await library.playableByIds([int.parse(id)]);
        if (songs.isNotEmpty) await engine.playSongs(songs);
      case 'playlist':
        final page = await library.songs(playlistId: int.parse(id), offset: 0, limit: 1000, query: '');
        final songs = await library.playableByIds([for (final s in page.items) s.id]);
        if (songs.isNotEmpty) await engine.playSongs(songs);
      case 'yt':
        final list = (await _lists()).where((l) => l.name == id).firstOrNull;
        if (list == null || list.videos.isEmpty) return;
        // The phone's own music waits while the TV plays the video.
        try {
          await engine.pause();
        } catch (e) {
          logProblem('pausing the music', e);
        }
        link.send(TvTo.ytPlay, {'name': list.name, 'ids': list.videos.take(tvMostVideos).toList()});
    }
  }
}
