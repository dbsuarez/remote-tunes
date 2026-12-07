/// "Play here": the browser plays the songs of the Cloud Library itself. [CloudPlayer] holds the catalog, the queue and the
/// sound; as a [PlaybackSession] (and its [MusicSource]) it lets the studio screen show and drive it the same way it does
/// another phone's player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import '../../core/protocol/protocol.dart';
import '../../core/session/playback_session.dart';
import '../../features/cloud/cloud_models.dart';
import '../../features/music/music_source.dart';
import 'browser_audio.dart';

class CloudPlayer extends ChangeNotifier implements PlaybackSession {
  CloudPlayer({required this.config, required CloudCatalog catalog, BrowserAudio? audio, http.Client? client, math.Random? random, this.lyricsFor})
      : _catalog = catalog,
        _audio = audio ?? CrossfadeAudio(JustAudioBrowser.new),
        _http = client ?? http.Client(),
        _random = random ?? math.Random() {
    _source = CloudMusicSource(this);
    _subs = [
      _audio.position.listen((p) {
        _fadeAtTheEnd(p);
        // Told once a second, not every few milliseconds.
        if (p.inSeconds != _positionSeconds) {
          _positionSeconds = p.inSeconds;
          notifyListeners();
        }
      }),
      _audio.duration.listen((d) {
        if (d != null && d > Duration.zero) _length = d;
        final s = d?.inSeconds ?? 0;
        if (s != _durationSeconds && s > 0) {
          _durationSeconds = s;
          notifyListeners();
        }
      }),
      _audio.playing.listen((p) {
        if (p != _playing) {
          _playing = p;
          notifyListeners();
        }
      }),
      _audio.completed.listen((_) => _ended()),
      _audio.problems.listen((m) {
        _problem = m;
        notifyListeners();
      }),
    ];
  }

  final CloudConfig config;

  /// Where the words come from (null: LRCLIB, asked from the browser).
  final Future<RemoteLyrics> Function(CloudSong song)? lyricsFor;
  CloudCatalog _catalog;
  final BrowserAudio _audio;
  final http.Client _http;
  final math.Random _random;
  late final CloudMusicSource _source;
  late final List<StreamSubscription<Object?>> _subs;

  CloudCatalog get catalog => _catalog;

  // --- what is playing
  /// The queue, in the order it plays (indexes into [_catalog.songs]).
  List<int> _queue = [];
  int _at = -1;
  bool _shuffle = false;
  RepeatMode _repeat = RepeatMode.off;
  double _volume = 0.8;
  bool _playing = false;
  int _positionSeconds = 0;
  int _durationSeconds = 0;
  String? _problem;

  /// Counts the changes of the queue, so a screen that shows it knows to read it again.
  int _revision = 0;

  /// The reason the last song could not be played (null: none).
  String? get problem => _problem;

  /// Songs have the numbers 1, 2, 3... (the places in the catalog) in the screen's terms.
  CloudSong? songOfId(int id) => id >= 1 && id <= _catalog.songs.length ? _catalog.songs[id - 1] : null;
  int idOf(CloudSong s) => _catalog.songs.indexOf(s) + 1;

  CloudSong? get current => _at >= 0 && _at < _queue.length ? _catalog.songs[_queue[_at]] : null;

  /// A new catalog (after a change): what plays goes on, the queue is kept where the songs still are.
  void updateCatalog(CloudCatalog c) {
    final keepId = current?.id;
    _catalog = c;
    if (keepId == null) return;
    final index = c.songs.indexWhere((s) => s.id == keepId);
    if (index < 0) {
      _queue = [];
      _at = -1;
    } else {
      _queue = [for (final i in _queue) if (i < c.songs.length) i];
      _at = _queue.indexOf(index).clamp(-1, _queue.length);
    }
    notifyListeners();
  }

  // --- PlaybackSession
  @override
  PlaybackState get state {
    final s = current;
    return PlaybackState(
      title: s?.title ?? '',
      artist: s?.artist ?? '',
      album: s?.album ?? '',
      songId: s == null ? null : idOf(s),
      isPlaying: _playing,
      positionSeconds: _positionSeconds,
      durationSeconds: _durationSeconds > 0 ? _durationSeconds : (s?.durationSeconds ?? 0),
      queueIndex: _at < 0 ? 0 : _at,
      queueLength: _queue.length,
      queueRevision: _revision,
      volume: _volume,
      repeatMode: _repeat,
      shuffleEnabled: _shuffle,
      source: 'cloud',
      error: _problem ?? '',
    );
  }

  @override
  bool get enabled => true;

  @override
  bool get isRemote => false;

  @override
  MusicSource get source => _source;

  @override
  Future<void> toggle() async {
    if (current == null) return;
    if (_playing) {
      await _audio.pause();
    } else {
      await _audio.play();
    }
  }

  @override
  Future<void> next() async {
    if (_queue.isEmpty) return;
    if (_at + 1 < _queue.length) {
      await _start(_at + 1, fade: true);
    } else if (_repeat != RepeatMode.off) {
      await _start(0, fade: true);
    }
  }

  @override
  Future<void> previous() async {
    if (_queue.isEmpty) return;
    // After a few seconds it goes back to the start of the song, as players do.
    if (_positionSeconds > 3) {
      await seek(0);
    } else if (_at > 0) {
      await _start(_at - 1, fade: true);
    } else {
      await seek(0);
    }
  }

  @override
  Future<void> seek(int seconds) async {
    _positionSeconds = seconds;
    notifyListeners();
    await _audio.seek(Duration(seconds: seconds));
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    notifyListeners();
    await _audio.setVolume(_volume);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setShuffle(bool enabled) async {
    if (_shuffle == enabled) return;
    _shuffle = enabled;
    // Turning it on shuffles what follows the song playing; turning it off puts the queue back in the order of the list.
    if (_queue.isNotEmpty && _at >= 0) {
      final playing = _queue[_at];
      if (enabled) {
        final rest = [..._queue.sublist(_at + 1)]..shuffle(_random);
        _queue = [..._queue.sublist(0, _at + 1), ...rest];
      } else {
        _queue = [..._queue]..sort();
        _at = _queue.indexOf(playing);
      }
      _revision++;
    }
    notifyListeners();
  }

  @override
  Future<void> setRepeat(RepeatMode mode) async {
    _repeat = mode;
    notifyListeners();
  }

  @override
  Future<void> setSleepTimer(int minutes, {bool finishSong = false}) async {}

  @override
  Future<void> setFavorite(int songId, bool favorite) async {}

  final _lyricsCache = <String, RemoteLyrics>{};

  @override
  Future<RemoteLyrics> lyrics(int songId) async {
    final s = songOfId(songId);
    if (s == null) return const RemoteLyrics();
    final cached = _lyricsCache[s.id];
    if (cached != null) return cached;
    if (lyricsFor case final ask?) {
      final answer = await ask(s);
      // A failed try is asked again next time.
      return answer.failed ? answer : _lyricsCache[s.id] = answer;
    }
    RemoteLyrics found = const RemoteLyrics();
    try {
      // LRCLIB lets browsers ask it directly. Only the title, artist, album and length go to it.
      final uri = Uri.https('lrclib.net', '/api/get', {
        'track_name': s.title,
        'artist_name': s.artist,
        if (s.album.isNotEmpty) 'album_name': s.album,
        if (s.durationSeconds > 0) 'duration': '${s.durationSeconds}',
      });
      final res = await _http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes));
        if (j is Map) {
          final synced = j['syncedLyrics'] is String ? j['syncedLyrics'] as String : '';
          final plain = j['plainLyrics'] is String ? j['plainLyrics'] as String : '';
          found = RemoteLyrics(found: synced.isNotEmpty || plain.isNotEmpty || j['instrumental'] == true, synced: synced, plain: plain, instrumental: j['instrumental'] == true, source: 'LRCLIB');
        }
      }
    } catch (_) {}
    return _lyricsCache[s.id] = found;
  }

  @override
  Widget art(int? songId, {required double size, double? radius}) {
    final s = songId == null ? null : songOfId(songId);
    final key = s?.artKey;
    Widget placeholder() => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(radius ?? 0)),
          child: Icon(Icons.music_note_rounded, size: size * 0.4, color: Colors.white38),
        );
    if (key == null || !config.canRead) return placeholder();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? 0),
      // A bucket without the web rule still shows its covers, as a plain picture of the page.
      child: Image.network(config.urlFor(key), width: size, height: size, fit: BoxFit.cover, webHtmlElementStrategy: WebHtmlElementStrategy.fallback, errorBuilder: (_, __, ___) => placeholder()),
    );
  }

  // --- playing
  /// Plays [songs] in order from [startId] (or the first); shuffled when shuffle is on.
  Future<void> playSongs(List<CloudSong> songs, {CloudSong? start}) async {
    if (songs.isEmpty) return;
    final indexes = [for (final s in songs) _catalog.songs.indexOf(s)].where((i) => i >= 0).toList();
    if (indexes.isEmpty) return;
    // With no song chosen: the first, or any of them when shuffle is on (shuffle play must not always begin with the same song).
    final first = start != null ? _catalog.songs.indexOf(start) : (_shuffle ? indexes[_random.nextInt(indexes.length)] : indexes.first);
    if (_shuffle) {
      final rest = [...indexes]..remove(first);
      rest.shuffle(_random);
      _queue = [first, ...rest];
      _revision++;
      await _start(0, fade: true);
    } else {
      _queue = indexes;
      _revision++;
      await _start(indexes.indexOf(first).clamp(0, indexes.length - 1), fade: true);
    }
  }

  /// Puts [songs] at the end of the queue (or right after the song playing).
  void enqueue(List<CloudSong> songs, {bool next = false}) {
    final add = [for (final s in songs) _catalog.songs.indexOf(s)].where((i) => i >= 0).toList();
    if (add.isEmpty) return;
    if (next && _at >= 0) {
      _queue = [..._queue.sublist(0, _at + 1), ...add, ..._queue.sublist(_at + 1)];
    } else {
      _queue = [..._queue, ...add];
    }
    _revision++;
    notifyListeners();
    if (_at < 0) _start(0);
  }

  /// The queue as the screen shows it.
  List<CloudSong> get queue => [for (final i in _queue) _catalog.songs[i]];
  int get queueIndex => _at;

  Future<void> playQueueAt(int index) => _start(index, fade: true);

  /// Which start is the latest: a song chosen while another is still loading takes over, and the slower one gives up.
  int _startToken = 0;

  /// How long one song fades into the next (zero: no fading). Only where the sound is a [CrossfadeAudio].
  Duration crossfade = Duration.zero;
  Duration _length = Duration.zero;
  bool _endTaken = false;

  /// Near the end of a song, fades into the one that follows.
  void _fadeAtTheEnd(Duration at) {
    if (crossfade <= Duration.zero || _endTaken || !_playing || _audio is! CrossfadeAudio) return;
    if (_repeat == RepeatMode.one || (_at + 1 >= _queue.length && _repeat != RepeatMode.queue)) return;
    // A song too short to fade just changes.
    if (_length < crossfade * 2 + const Duration(seconds: 6) || at < _length - crossfade) return;
    _endTaken = true;
    unawaited(_start(_at + 1 < _queue.length ? _at + 1 : 0, fade: true));
  }

  Future<void> _start(int index, {bool fade = false}) async {
    if (index < 0 || index >= _queue.length) return;
    final mine = ++_startToken;
    final blend = fade && _playing && crossfade > Duration.zero;
    _at = index;
    _positionSeconds = 0;
    _durationSeconds = 0;
    _problem = null;
    final s = _catalog.songs[_queue[index]];
    _length = Duration(seconds: s.durationSeconds);
    _endTaken = false;
    notifyListeners();
    final audio = _audio;
    if (blend && audio is CrossfadeAudio) {
      await audio.fadeTo(config.urlFor(s.audioKey), crossfade);
      return;
    }
    await _audio.setSource(config.urlFor(s.audioKey));
    if (mine != _startToken) return;
    await _audio.setVolume(_volume);
    if (mine != _startToken) return;
    await _audio.play();
  }

  Future<void> _ended() async {
    if (_repeat == RepeatMode.one && _at >= 0) {
      await _start(_at);
    } else if (_at + 1 < _queue.length) {
      await _start(_at + 1);
    } else if (_repeat == RepeatMode.queue && _queue.isNotEmpty) {
      await _start(0);
    } else {
      _playing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _audio.dispose();
    super.dispose();
  }
}

/// The library and queue of the cloud, in the terms the screens use for any music source. A song's number is its place in
/// the catalog, a playlist's number its place in the list.
class CloudMusicSource implements MusicSource {
  CloudMusicSource(this._player);

  final CloudPlayer _player;

  CloudCatalog get _c => _player.catalog;

  RemoteSong _remote(CloudSong s) => RemoteSong(
        id: _player.idOf(s),
        title: s.title,
        artist: s.artist,
        album: s.album,
        durationSeconds: s.durationSeconds,
        trackNumber: s.track,
      );

  List<CloudSong> _list({String query = '', String? artist, String? album, int? playlistId}) {
    if (playlistId != null && playlistId >= 1 && playlistId <= _c.playlists.length) {
      final list = _c.songsOfPlaylist(_c.playlists[playlistId - 1]);
      return query.isEmpty ? list : list.where((s) => '${s.title} ${s.artist} ${s.album}'.toLowerCase().contains(query.toLowerCase())).toList();
    }
    var list = query.isEmpty ? [..._c.songs] : _c.search(query);
    if (artist != null && album == null) list = _c.songsOfArtist(artist);
    if (album != null) {
      final match = _c.albums.where((a) => a.title == album && (artist == null || a.artist == artist)).firstOrNull;
      list = match == null ? const [] : _c.songsOfAlbum(match);
    }
    return list;
  }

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
    final all = _list(query: query, artist: artist, album: album, playlistId: playlistId);
    final page = all.skip(offset).take(limit).toList();
    return LibraryPage(items: [for (final s in page) _remote(s)], total: all.length, offset: offset, totalSeconds: all.fold(0, (a, s) => a + s.durationSeconds));
  }

  @override
  Future<LibraryPage<RemotePlaylist>> playlists({String query = '', int offset = 0, int limit = 50}) async {
    final all = [
      for (var i = 0; i < _c.playlists.length; i++)
        if (query.isEmpty || _c.playlists[i].name.toLowerCase().contains(query.toLowerCase()))
          RemotePlaylist(id: i + 1, name: _c.playlists[i].name, songCount: _c.songsOfPlaylist(_c.playlists[i]).length),
    ];
    return LibraryPage(items: all.skip(offset).take(limit).toList(), total: all.length, offset: offset);
  }

  @override
  Future<LibraryPage<RemoteArtist>> artists({String query = '', int offset = 0, int limit = 50}) async {
    final all = [
      for (final a in _c.artists)
        if (query.isEmpty || a.name.toLowerCase().contains(query.toLowerCase())) RemoteArtist(name: a.name, songCount: a.songs, albumCount: a.albums),
    ];
    return LibraryPage(items: all.skip(offset).take(limit).toList(), total: all.length, offset: offset);
  }

  @override
  Future<LibraryPage<RemoteAlbum>> albums({String query = '', String? artist, int offset = 0, int limit = 50}) async {
    final all = [
      for (final a in _c.albums)
        if ((artist == null || a.artist == artist) && (query.isEmpty || a.title.toLowerCase().contains(query.toLowerCase())))
          RemoteAlbum(name: a.title, artist: a.artist, songCount: a.songs),
    ];
    return LibraryPage(items: all.skip(offset).take(limit).toList(), total: all.length, offset: offset);
  }

  @override
  Future<void> playSongs(List<int> songIds, {int? startSongId, bool keepQueue = false}) async {
    final songs = [for (final id in songIds) if (_player.songOfId(id) case final s?) s];
    await _player.playSongs(songs, start: startSongId == null ? null : _player.songOfId(startSongId));
  }

  @override
  Future<void> queueSongs(List<int> songIds, {bool playNext = false}) async {
    _player.enqueue([for (final id in songIds) if (_player.songOfId(id) case final s?) s], next: playNext);
  }

  @override
  Future<QueueSnapshot> loadQueue() async {
    final q = _player.queue;
    return QueueSnapshot(
      items: [for (var i = 0; i < q.length; i++) RemoteQueueItem(queueItemId: i + 1, song: _remote(q[i]), isCurrent: i == _player.queueIndex)],
      currentIndex: _player.queueIndex,
      revision: q.length,
    );
  }

  @override
  Future<void> playQueueItem(int queueItemId) => _player.playQueueAt(queueItemId - 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
