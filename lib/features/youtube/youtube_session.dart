/// Lets the app's own Now Playing screen drive YouTube's player: the player is the truth (what plays, where it is, the
/// order of the list), this passes it on and passes the buttons back.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import '../../core/protocol/protocol.dart';
import '../../core/session/playback_session.dart';
import '../music/music_source.dart';
import 'youtube_names.dart';
import 'youtube_player.dart';

class YtSession implements PlaybackSession {
  YtSession(this.player, {required this.names, required this.onChanged, http.Client? client}) : _http = client ?? http.Client() {
    _events = player.events.listen(_heard);
    unawaited(names.load());
  }

  /// The names of videos (shared with the lists).
  final YtNames names;

  /// Shuffle and repeat are kept for next time.
  static const _kShuffle = 'rt.youtube.shuffle';
  static const _kRepeat = 'rt.youtube.repeat';
  late final Future<void> _remembered = _remember();

  Future<void> _remember() async {
    final prefs = await SharedPreferences.getInstance();
    _shuffle = prefs.getBool(_kShuffle) ?? false;
    final name = prefs.getString(_kRepeat);
    _repeat = RepeatMode.values.where((m) => m.name == name).firstOrNull ?? RepeatMode.off;
  }

  final YtPlayer player;
  final VoidCallback onChanged;
  final http.Client _http;
  late final StreamSubscription<YtEvent> _events;
  late final YtQueue _queue = YtQueue._(this);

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
  bool _closed = false;

  int _number(String id) {
    var i = _numbered.indexOf(id);
    if (i < 0) {
      _numbered.add(id);
      i = _numbered.length - 1;
    }
    return i + 1;
  }

  Future<void> load(YtRequest request) async {
    await _remembered;
    problem = null;
    _unshuffled = const [];
    var asked = request;
    if (_shuffle && request.videos.length > 1) {
      // The one asked for first, then the others in a shuffled order.
      _unshuffled = request.videos;
      final first = request.start.clamp(0, request.videos.length - 1);
      asked = YtRequest(videos: [request.videos[first], ...[...request.videos]..removeAt(first)..shuffle()]);
    }
    await player.load(asked);
    if (_repeat != RepeatMode.off) await player.setRepeat(_repeat);
    onChanged();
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
    if (title != null && videoId.isNotEmpty) names.note(videoId, title, e.author ?? '');
    _position = e.position ?? _position;
    _duration = e.duration ?? _duration;
    _playing = e.isPlaying ?? _playing;
    if (e.index != null && e.index != _index) _index = e.index!;
    final list = e.videos;
    if (list != null && list.join() != videos.join()) {
      videos = list;
      _revision++;
      unawaited(names.lookUp(list, progress: () {
        if (_closed) return;
        _revision++;
        onChanged();
      }));
      // A list YouTube gave (not its videos one by one) is shuffled once it is known.
      if (_shuffle && _unshuffled.isEmpty && list.length > 1) unawaited(_reorder(true));
    }
    onChanged();
  }

  void dispose() {
    _closed = true;
    _sleep?.cancel();
    _events.cancel();
  }

  @override
  PlaybackState get state {
    final named = names[videoId];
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
    unawaited(SharedPreferences.getInstance().then((p) => p.setBool(_kShuffle, enabled)));
    await _reorder(enabled);
  }

  Future<void> _reorder(bool enabled) async {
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
  Future<void> setRepeat(RepeatMode mode) async {
    _repeat = mode;
    onChanged();
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_kRepeat, mode.name)));
    await player.setRepeat(mode);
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
              title: s.names.titleOf(s.videos[i], i + 1),
              artist: s.names[s.videos[i]]?.by ?? '',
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
