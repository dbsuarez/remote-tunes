/// What the phone shows a TV to choose from, and what it does when the TV chooses: the home screen's rows (Tube-oke lists, playlists,
/// recent and new songs), the answer to a search, and playing a card. The TV only shows and asks; the phone does the playing.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import '../youtube/youtube_lists.dart';
import '../../core/protocol/library_models.dart';
import 'cast_ports.dart';
import 'tv_protocol.dart';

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
    } catch (_) {}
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
    } catch (_) {}
    for (final (view, title) in [(LibraryView.recent, 'Recently played'), (LibraryView.newest, 'New in your music')]) {
      try {
        final page = await library.songs(view: view, offset: 0, limit: 24, query: '');
        if (page.items.isNotEmpty) rows.add({'title': title, 'cards': [for (final s in page.items) _song(s)]});
      } catch (_) {}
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
    } catch (_) {}
    try {
      final page = await library.songs(query: text, offset: 0, limit: 40);
      cards.addAll([for (final s in page.items) _song(s)]);
    } catch (_) {}
    return cards;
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
        } catch (_) {}
        link.send(TvTo.ytPlay, {'name': list.name, 'ids': list.videos.take(tvMostVideos).toList()});
    }
  }
}
