/// Lets the app's own Now Playing screen drive YouTube's player: the player is the truth (what plays, where it is, the
/// order of the list), this passes it on and passes the buttons back.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import '../../core/protocol/protocol.dart';
import '../../core/session/playback_session.dart';
import '../music/music_source.dart';
import 'youtube_player.dart';

const _kTitles = 'rt.youtube.titles';

class YtSession implements PlaybackSession {
  YtSession(this.player, {required this.onChanged, http.Client? client}) : _http = client ?? http.Client() {
    _events = player.events.listen(_heard);
    unawaited(_readTitles());
  }

  final YtPlayer player;
  final VoidCallback onChanged;
  final http.Client _http;
  late final StreamSubscription<YtEvent> _events;
  late final YtQueue _queue = YtQueue._(this);

  /// Name and channel of the videos seen so far.
  final Map<String, ({String title, String by})> _titles = {};

  /// A number for each video, as the queue's rows want one.
  final List<String> _numbered = [];

  List<String> videos = const [];
  String videoId = '';
  String? problem;
  int _index = 0;
  int _position = 0;
  int _duration = 0;
  bool _playing = false;
  double _volume = 1;
  double _speed = 1;
  bool _shuffle = false;

  /// The list as it was before shuffling.
  List<String> _unshuffled = const [];
  RepeatMode _repeat = RepeatMode.off;
  int _revision = 0;
  Timer? _sleep;
  int _sleepLeft = 0;
  bool _sleepAfterSong = false;
  int _naming = 0;
  bool _closed = false;

  int _number(String id) {
    var i = _numbered.indexOf(id);
    if (i < 0) {
      _numbered.add(id);
      i = _numbered.length - 1;
    }
    return i + 1;
  }

  Future<void> load(YtRequest request) {
    problem = null;
    _shuffle = false;
    _unshuffled = const [];
    return player.load(request);
  }

  void _heard(YtEvent e) {
    if (_closed) return;
    final id = e.videoId;
    if (id != null && id.isNotEmpty && id != videoId) {
      // The sleep timer was waiting for the song to end.
      if (_sleepAfterSong && videoId.isNotEmpty) {
        _sleepAfterSong = false;
        unawaited(player.pause());
      }
      videoId = id;
      problem = null;
    }
    if (e.problem != null) problem = e.problem;
    final title = e.title;
    if (title != null && title.isNotEmpty && videoId.isNotEmpty) _titles[videoId] = (title: title, by: e.author ?? '');
    _position = e.position ?? _position;
    _duration = e.duration ?? _duration;
    _playing = e.isPlaying ?? _playing;
    if (e.index != null && e.index != _index) _index = e.index!;
    final list = e.videos;
    if (list != null && list.join() != videos.join()) {
      videos = list;
      _revision++;
      unawaited(_name(list));
    }
    onChanged();
  }

  Future<void> _readTitles() async {
    try {
      final saved = jsonDecode((await SharedPreferences.getInstance()).getString(_kTitles) ?? '{}') as Map;
      for (final e in saved.entries) {
        _titles['${e.key}'] ??= (title: '${(e.value as List)[0]}', by: '${(e.value as List)[1]}');
      }
    } catch (_) {}
  }

  /// Looks up the names the queue does not have yet (YouTube's public lookup for a video's title, no key), a few at a
  /// time, and keeps them.
  Future<void> _name(List<String> ids) async {
    final turn = ++_naming;
    await _readTitles();
    final missing = [for (final id in ids) if (!_titles.containsKey(id)) id];
    for (var i = 0; i < missing.length; i += 4) {
      if (_closed || turn != _naming) return;
      await Future.wait(missing.skip(i).take(4).map(_nameOne));
      // The queue is read again now and then, not for every name.
      if (_closed) return;
      if (i % 16 == 0 || i + 4 >= missing.length) {
        _revision++;
        onChanged();
      }
    }
    if (_closed) return;
    _revision++;
    onChanged();
    final keep = _titles.entries.toList();
    await (await SharedPreferences.getInstance()).setString(
        _kTitles, jsonEncode({for (final e in keep.skip(keep.length > 1000 ? keep.length - 1000 : 0)) e.key: [e.value.title, e.value.by]}));
  }

  Future<void> _nameOne(String id) async {
    try {
      final r = await _http
          .get(Uri.https('www.youtube.com', '/oembed', {'url': 'https://www.youtube.com/watch?v=$id', 'format': 'json'}))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      _titles[id] = (title: '${j['title'] ?? ''}', by: '${j['author_name'] ?? ''}');
    } catch (_) {
      // It keeps its number until another time.
    }
  }

  void dispose() {
    _closed = true;
    _sleep?.cancel();
    _events.cancel();
  }

  @override
  PlaybackState get state {
    final named = _titles[videoId];
    return PlaybackState(
      title: named?.title ?? (videoId.isEmpty ? 'Loading…' : ''),
      artist: named?.by ?? '',
      positionSeconds: _position,
      durationSeconds: _duration,
      isPlaying: _playing,
      queueIndex: _index,
      queueLength: videos.length,
      queueRevision: _revision,
      volume: _volume,
      speed: _speed,
      shuffleEnabled: _shuffle,
      repeatMode: _repeat,
      sleepTimerSeconds: _sleepLeft,
      sleepAfterSong: _sleepAfterSong,
      error: problem ?? '',
      source: 'youtube',
    );
  }

  @override
  bool get enabled => true;

  @override
  bool get isRemote => false;

  @override
  MusicSource get source => _queue;

  @override
  Future<void> toggle() => _playing ? player.pause() : player.play();

  @override
  Future<void> next() => player.next();

  @override
  Future<void> previous() => player.previous();

  @override
  Future<void> seek(int seconds) {
    _position = seconds;
    return player.seek(seconds);
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume;
    onChanged();
    return player.setVolume(volume);
  }

  @override
  Future<void> setSpeed(double speed) {
    _speed = speed;
    onChanged();
    return player.setSpeed(speed);
  }

  /// YouTube's own shuffle leaves the list where it cannot move on, so the app shuffles it and hands it back, at the
  /// same place in the same video.
  @override
  Future<void> setShuffle(bool enabled) async {
    if (enabled == _shuffle) return;
    _shuffle = enabled;
    onChanged();
    if (videos.length < 2) return;
    final List<String> order;
    if (enabled) {
      _unshuffled = videos;
      final now = _index.clamp(0, videos.length - 1);
      order = [videos[now], ...[...videos]..removeAt(now)..shuffle()];
    } else {
      order = _unshuffled.isEmpty ? videos : _unshuffled;
    }
    final at = order.indexOf(videoId);
    await player.load(YtRequest(videos: order, start: at < 0 ? 0 : at, at: _position, paused: !_playing));
  }

  @override
  Future<void> setRepeat(RepeatMode mode) {
    _repeat = mode;
    onChanged();
    return player.setRepeat(mode);
  }

  @override
  Future<void> setSleepTimer(int minutes, {bool finishSong = false}) async {
    _sleep?.cancel();
    _sleepAfterSong = false;
    _sleepLeft = minutes * 60;
    if (minutes > 0) {
      _sleep = Timer.periodic(const Duration(seconds: 1), (t) {
        if (--_sleepLeft <= 0) {
          t.cancel();
          _sleepLeft = 0;
          if (finishSong) {
            _sleepAfterSong = true;
          } else {
            unawaited(player.pause());
          }
        }
        onChanged();
      });
    }
    onChanged();
  }

  @override
  Future<void> setFavorite(int songId, bool favorite) async {}

  @override
  Future<RemoteLyrics> lyrics(int songId) => throw UnimplementedError('No lyrics for YouTube');

  /// The video takes the cover's place, so there is no cover to draw.
  @override
  Widget art(int? songId, {required double size, double? radius}) => const SizedBox.shrink();
}

/// The list YouTube's player holds, as the queue sheet reads it. It is not a library: only the queue is answered.
class YtQueue implements MusicSource {
  YtQueue._(this._session);

  final YtSession _session;

  @override
  Future<QueueSnapshot> loadQueue() async {
    final s = _session;
    return QueueSnapshot(
      currentIndex: s._index,
      revision: s._revision,
      items: [
        for (var i = 0; i < s.videos.length; i++)
          RemoteQueueItem(
            queueItemId: i,
            isCurrent: i == s._index,
            song: RemoteSong(
              id: s._number(s.videos[i]),
              title: s._titles[s.videos[i]]?.title ?? 'Video ${i + 1}',
              artist: s._titles[s.videos[i]]?.by ?? '',
              album: '',
            ),
          ),
      ],
    );
  }

  @override
  Future<void> playQueueItem(int queueItemId) => _session.player.playAt(queueItemId);

  @override
  Future<Uint8List?> artFor(int songId, {int size = 96}) async {
    if (songId <= 0 || songId > _session._numbered.length) return null;
    final r = await _session._http
        .get(Uri.https('i.ytimg.com', '/vi/${_session._numbered[songId - 1]}/default.jpg'))
        .timeout(const Duration(seconds: 10));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
