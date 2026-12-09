import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_aware_engine.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/tv/cast_ports.dart';
import 'package:remote_tunes/features/tv/tv_cast_controller.dart';
import 'package:remote_tunes/features/tv/tv_catalogue.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

RemoteSong _song(int id, String title, [String artist = 'Band']) => RemoteSong(id: id, title: title, artist: artist, album: 'A');

class _Library implements PlayerLibrary {
  final songsByView = <String, List<RemoteSong>>{
    LibraryView.recent: [RemoteSong(id: 1, title: 'One', artist: 'Band', album: 'A')],
  };
  final all = [_song(1, 'One'), _song(2, 'Killing in the Name', 'Rage'), _song(3, 'Bulls on Parade', 'Rage')];

  @override
  Future<LibraryPage<RemotePlaylist>> playlists({String query = '', int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemotePlaylist(id: 5, name: 'Road trip', songCount: 2), RemotePlaylist(id: 6, name: 'Empty', songCount: 0)], total: 2, offset: 0);

  @override
  Future<LibraryPage<RemoteSong>> songs({String query = '', String? artist, String? album, String? view, int? playlistId, int? folderId, String? groupKind, String? groupValue, String? sort, int offset = 0, int limit = 50}) async {
    List<RemoteSong> items;
    if (artist != null && album == null) {
      items = all.where((s) => s.artist == artist).toList();
    } else if (album != null) {
      items = album == 'A' ? all : const [];
    } else if (groupKind != null) {
      items = groupValue == 'Rock' ? [all[1], all[2]] : const [];
    } else if (folderId != null) {
      items = folderId == 9 ? [all[0]] : const [];
    } else if (playlistId == 5) {
      items = [all[1], all[2]];
    } else if (playlistId != null) {
      items = const [];
    } else if (view != null) {
      items = songsByView[view] ?? const [];
    } else if (query.isNotEmpty) {
      items = all.where((s) => '${s.title} ${s.artist}'.toLowerCase().contains(query.toLowerCase())).toList();
    } else {
      items = all;
    }
    return LibraryPage(items: items.take(limit).toList(), total: items.length, offset: 0);
  }

  @override
  Future<LibraryPage<RemoteArtist>> artists({String query = '', int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemoteArtist(name: 'Band', songCount: 1, albumCount: 1), RemoteArtist(name: 'Rage', songCount: 2, albumCount: 1)], total: 2, offset: 0);

  @override
  Future<LibraryPage<RemoteAlbum>> albums({String query = '', String? artist, int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemoteAlbum(name: 'A', artist: 'Band', songCount: 3)], total: 1, offset: 0);

  @override
  Future<LibraryPage<RemoteGroup>> groups({required String kind, String query = '', int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemoteGroup(name: 'Rock', songCount: 2)], total: 1, offset: 0);

  @override
  Future<RemoteFolder?> folderRoot() async => const RemoteFolder(id: 1, name: 'Music', songCount: 0, hasChildren: true);

  @override
  Future<LibraryPage<RemoteFolder>> folderChildren({int? parentId, String query = '', int offset = 0, int limit = 50}) async => parentId == 1
      ? const LibraryPage(items: [RemoteFolder(id: 9, name: 'Rock', songCount: 1)], total: 1, offset: 0)
      : const LibraryPage(items: [], total: 0, offset: 0);

  @override
  Future<List<PlayableSong>> playableByIds(List<int> ids) async => [for (final id in ids) PlayableSong(id: id, title: 'S$id', artist: 'x', album: 'A', filePath: '/m/$id.mp3')];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine implements QueueAwareEngine {
  final calls = <String>[];
  final played = <List<int>>[];
  final starts = <int?>[];
  final queued = <(List<int>, bool)>[];
  final _states = StreamController<PlaybackState>.broadcast();
  QueueSnapshot snapshot = const QueueSnapshot();

  @override
  PlaybackState state = const PlaybackState(songId: 1, title: 'One', artist: 'Band', durationSeconds: 200, positionSeconds: 5, isPlaying: true);
  @override
  Stream<PlaybackState> get states => _states.stream;
  @override
  PlayableSong? get currentSong => const PlayableSong(id: 1, title: 'One', artist: 'Band', album: 'A', filePath: '/m/one.mp3');
  @override
  PlayableSong? get upcomingSong => null;
  @override
  int? get clockMs => 100;
  @override
  int get fadingInMs => 0;
  @override
  ({int atMs, int overMs})? get endFade => null;
  @override
  QueueSnapshot queueSnapshot() => snapshot;
  @override
  Future<void> setSilent(bool silent) async {}
  @override
  Future<void> playSongs(List<PlayableSong> songs, {int? startIndex}) async {
    played.add([for (final s in songs) s.id]);
    starts.add(startIndex);
  }

  @override
  Future<void> enqueue(List<PlayableSong> songs, {bool playNext = false}) async => queued.add(([for (final s in songs) s.id], playNext));
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> playQueueItem(int id) async => calls.add('item $id');
  @override
  Future<void> setShuffle(bool on) async => calls.add('shuffle $on');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements CastSource {
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Map<String, Object?> audioAt(int songId) => {'path': '/cast/audio/$songId', 'port': 1, 'key': 'k'};
  @override
  String artAt(int songId) => '/cast/art/$songId';
}

class _Link implements CastLink {
  final asks = StreamController<Map<String, Object?>>.broadcast();
  final all = <(String, Map<String, Object?>)>[];
  @override
  String get tv => 'Living room';
  @override
  Stream<Map<String, Object?>> get messages => asks.stream;
  @override
  Stream<bool> get back => const Stream.empty();
  @override
  Future<void> get lost => Completer<void>().future;
  @override
  bool get isLost => false;
  @override
  void send(String kind, [Map<String, Object?> data = const {}]) => all.add((kind, data));
  @override
  Future<void> release() async {}

  Iterable<Map<String, Object?>> of(String kind) => all.where((e) => e.$1 == kind).map((e) => e.$2);
}

void main() {
  late _Library library;
  late _Engine engine;
  late _Link link;
  late TvCatalogue catalogue;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'rt.youtube.lists': jsonEncode({
        'lists': [
          {'name': "Dante's List", 'videos': ['aaaaaaaaaaa', 'bbbbbbbbbbb']},
        ],
      }),
    });
    library = _Library();
    engine = _Engine();
    link = _Link();
    catalogue = TvCatalogue(library: library, engine: engine, server: _Source(), link: link, bundled: () async => null);
  });

  test('the home rows: Tube-oke lists, playlists with a cover from their first song, recent songs; a row with nothing in it is left out', () async {
    final rows = await catalogue.home();
    expect([for (final r in rows) r['title']], ['Tube-oke lists', 'Your playlists', 'Recently played']);
    final yt = (rows[0]['cards'] as List).single as Map;
    expect(yt['kind'], 'yt');
    expect(yt['sub'], '2 videos');
    final playlists = rows[1]['cards'] as List;
    expect((playlists.first as Map)['art'], '/cast/art/2');
    expect((playlists.last as Map).containsKey('art'), isFalse, reason: 'an empty playlist has no cover');
  });

  test('a search finds Tube-oke lists by name and songs by title or artist; an empty search finds nothing', () async {
    final found = await catalogue.search('rage');
    expect([for (final c in found) c['t']], ['Killing in the Name', 'Bulls on Parade']);
    final lists = await catalogue.search('dante');
    expect(lists.first['kind'], 'yt');
    expect(await catalogue.search('  '), isEmpty);
  });

  test('choosing a card: a song plays, a playlist plays all its songs, a Tube-oke list goes to the TV and the phone waits', () async {
    await catalogue.open('song', '2');
    expect(engine.played.last, [2]);
    await catalogue.open('playlist', '5');
    expect(engine.played.last, [2, 3]);
    await catalogue.open('yt', "Dante's List");
    expect(engine.calls, contains('pause'));
    final sent = link.of(TvTo.ytPlay).single;
    expect(sent['ids'], ['aaaaaaaaaaa', 'bbbbbbbbbbb']);
    expect(sent['name'], "Dante's List");
    await catalogue.open('yt', 'a list that was deleted');
    expect(link.of(TvTo.ytPlay), hasLength(1));
  });

  test('the library lists: the groups, then what is in each, a page at a time', () async {
    Future<List<String>> titles(String kind, String id) async => [for (final c in (await catalogue.list(kind, id, 0)).cards) '${c['t']}'];
    expect(await titles('cat', 'playlists'), ['Road trip', 'Empty']);
    expect(await titles('cat', 'artists'), ['Band', 'Rage']);
    expect(await titles('cat', 'albums'), ['A']);
    expect(await titles('cat', 'genres'), ['Rock']);
    expect(await titles('cat', 'years'), ['Rock']);
    expect(await titles('cat', 'recent'), ['One']);
    expect(await titles('cat', 'songs'), ['One', 'Killing in the Name', 'Bulls on Parade']);
    expect(await titles('artist', 'Rage'), ['Killing in the Name', 'Bulls on Parade']);
    expect(await titles('playlist', '5'), ['Killing in the Name', 'Bulls on Parade']);
    expect(await titles('album', '["Band","A"]'), ['One', 'Killing in the Name', 'Bulls on Parade']);
    expect(await titles('group', '["genre","Rock"]'), ['Killing in the Name', 'Bulls on Parade']);
    final folders = await catalogue.list('cat', 'folders', 0);
    expect([for (final c in folders.cards) c['kind']], ['folder'], reason: 'the folder Music holds a folder and no songs');
    final inner = await catalogue.list('folder', '9', 0);
    expect([for (final c in inner.cards) c['t']], ['One']);
    expect(inner.total, 1);
    final albums = await catalogue.list('cat', 'albums', 0);
    expect(albums.cards.single['art'], '/cast/art/1', reason: 'an album shows the cover of its first song');
  });

  test('playing a list from a song, shuffled, and adding one song to the queue', () async {
    await catalogue.playAll('artist', 'Rage', startId: 3);
    expect(engine.played.last, [2, 3]);
    expect(engine.starts.last, 1, reason: 'it starts at the song that was chosen');
    expect(engine.calls.last, 'shuffle false');
    await catalogue.playAll('cat', 'songs', shuffle: true);
    expect(engine.calls.last, 'shuffle true');
    expect(engine.starts.last, isNull);
    await catalogue.enqueue(2, next: true);
    await catalogue.enqueue(3);
    expect([for (final q in engine.queued) '${q.$1} ${q.$2}'], ['[2] true', '[3] false']);
  });

  test('a cast tells the TV the skin, the home rows and the queue, and answers what the TV asks', () async {
    engine.snapshot = QueueSnapshot(
      items: [
        RemoteQueueItem(queueItemId: 11, song: _song(1, 'One'), isCurrent: true),
        RemoteQueueItem(queueItemId: 12, song: _song(2, 'Two'), isCurrent: false),
      ],
      currentIndex: 0,
      revision: 1,
    );
    var typed = 0;
    final cast = TvCastController(
      engine: engine,
      server: _Source(),
      link: link,
      library: library,
      skin: () => {'primary': 1},
      catalogue: catalogue,
      onTyping: () => typed++,
    );
    await cast.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(link.of(TvTo.skin).single, {'primary': 1});
    final queue = link.of(TvTo.castQueue).first;
    expect([for (final i in queue['items'] as List) (i as Map)['t']], ['Two'], reason: 'only what follows the song that is playing');
    expect(link.of(TvTo.catalogue), isNotEmpty);

    link.asks.add({'t': TvFrom.ask, 'what': 'search', 'q': 'rage'});
    link.asks.add({'t': TvFrom.ask, 'what': 'playItem', 'id': 12});
    link.asks.add({'t': TvFrom.ask, 'what': 'typing'});
    link.asks.add({'t': TvFrom.ask, 'what': 'open', 'kind': 'song', 'id': 2});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect([for (final c in link.of(TvTo.results).single['cards'] as List) (c as Map)['t']], ['Killing in the Name', 'Bulls on Parade']);
    expect(engine.calls, contains('item 12'));
    expect(typed, 1);
    expect(engine.played.last, [2]);

    cast.typed('rage');
    expect(link.of(TvTo.searchText).single, {'q': 'rage'});
    await cast.stop();
    expect(link.of(TvTo.ytStop), isNotEmpty, reason: 'ending the cast ends a Tube-oke video on the TV too');
  });
}
