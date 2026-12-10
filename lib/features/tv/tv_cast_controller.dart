/// Casting this phone's music to a TV: the phone stays the brain (the queue, the buttons, the position); the TV is told which song
/// to play and where it is, fetches it from [CastFileServer] and plays it. The phone's own speaker is made silent meanwhile.
/// See docs/26_TV_MODE.md.
library;

import 'dart:async';

import '../../core/models/enums.dart' show RepeatMode;
import '../../core/protocol/protocol.dart';
import '../player/queue_aware_engine.dart';
import '../karaoke/stage_lyrics.dart';
import '../player/playback_log.dart';
import '../player/queue/playable_song.dart';
import '../player/server/player_library.dart';
import 'cast_ports.dart';
import 'tv_karaoke_host.dart';
import 'tv_catalogue.dart';
import 'tv_protocol.dart';
import 'tv_log.dart';

class TvCastController {
  TvCastController({required this.engine, required this.server, required this.link, required this.library, this.pauseAtEnd = false, this.resendEvery = const Duration(seconds: 4), this.skin, this.catalogue, this.onTyping, this.karaoke});

  final QueueAwareEngine engine;
  final CastSource server;
  final CastLink link;

  /// The music is paused when the casting ends, instead of coming out of this phone's speaker.
  final bool pauseAtEnd;

  /// Where the words of a song come from.
  final PlayerLibrary library;

  /// The colours the owner chose (told to the TV so its screens match), what the TV browses and chooses from, and what happens when the
  /// TV's search box wants the phone's keyboard.
  final Map<String, Object?> Function()? skin;
  final TvCatalogue? catalogue;
  final void Function()? onTyping;

  /// Karaoke chosen on the TV (its songs, its waiting list).
  final TvKaraokeHost? karaoke;
  int _queueRev = -1;
  int _queueAt = -2;
  final Duration resendEvery;

  StreamSubscription<PlaybackState>? _states;
  StreamSubscription<Map<String, Object?>>? _asks;
  StreamSubscription<bool>? _backs;
  Timer? _timer;
  bool _on = false;
  String? _songKey;
  String? _readyKey;
  (String, String)? _told;
  bool _playing = false;
  double _volume = 1;
  double _speed = 1;

  // Where the song was last told to the TV, and when: the position it should be at now, to see a jump.
  int _refMs = 0;
  DateTime _refAt = DateTime.now();

  // The position and clock last seen: one that stands still while playing is not to be followed.
  int _seenMs = 0;
  int? _seenClock;
  bool _saidStuck = false;
  bool _greeted = false;

  /// The TV is lent to karaoke: the music says nothing to it meanwhile.
  bool _lent = false;
  bool get isLent => _lent;

  /// Karaoke takes the TV: the music waits and what the TV shows of it is put away.
  void lend() {
    _lent = true;
    _songKey = null;
    _readyKey = null;
    unawaited(engine.pause().catchError((_) {}));
    karaoke?.drop();
    link.send(TvTo.castStop);
    link.send(TvTo.ytStop);
    link.send(TvTo.unload);
  }

  /// Karaoke is done with the TV: its home screen shows again.
  void takeBack() {
    if (!_on || !_lent) return;
    _lent = false;
    _greeted = false;
    _queueRev = -1;
    link.send(TvTo.unload);
    _changed(engine.state);
    unawaited(_browse());
  }

  bool get isOn => _on;

  /// The TV's name.
  String get tv => link.tv;

  Future<void> start() async {
    if (_on) return;
    _on = true;
    await server.start();
    await engine.setSilent(true);
    _states = engine.states.listen(_changed);
    _asks = link.messages.listen(_asked);
    _backs = link.back.listen(_cameBack);
    _timer = Timer.periodic(resendEvery, (_) => _resend());
    unawaited(link.lost.then((_) => stop()));
    _sendSkin();
    _changed(engine.state);
    // The TV shows its home screen as soon as it has something to choose from.
    unawaited(_browse());
  }

  void _sendSkin() {
    final s = skin?.call();
    if (s != null) link.send(TvTo.skin, s);
  }

  /// What follows the song that is playing, for the TV's queue card (only when it changed).
  void _sendQueue({bool force = false}) {
    try {
      final q = engine.queueSnapshot();
      if (!force && q.revision == _queueRev && q.currentIndex == _queueAt) return;
      _queueRev = q.revision;
      _queueAt = q.currentIndex;
      final after = q.items.skip(q.currentIndex + 1).take(30);
      link.send(TvTo.castQueue, {
        'name': 'Next in the queue',
        'items': [
          for (final i in after) {'id': i.queueItemId, 't': i.song.title, 'a': i.song.artist, if (i.song.id > 0) 'art': server.artAt(i.song.id)},
        ],
      });
    } catch (e) {
      logProblem('sending the queue', e);
      // No queue to show: the card stays empty.
    }
  }

  int _expectedMs() => _refMs + (_playing ? (DateTime.now().difference(_refAt).inMilliseconds * _speed).round() : 0);

  /// How the TV gets [song]: a file of this phone from this phone's server, an internet or cloud song from its own address.
  Map<String, Object?> _where(PlayableSong song) => song.isUrl ? {'url': song.url} : server.audioAt(song.id);

  /// What is told to know a song by: its address, or its library number.
  String _keyOf(PlayableSong song) => song.isUrl ? song.url! : 'lib:${song.id}';

  /// When this song fades into the next, for a speaker that can fade too (a TV screen ignores it).
  Map<String, Object?> get _fades => {
        if (engine.endFade case final f?) ...{'fadeAtMs': f.atMs, 'fadeOverMs': f.overMs},
      };

  void _changed(PlaybackState s) {
    if (!_on || _lent) return;
    final song = engine.currentSong;
    if (song == null || (!song.isUrl && song.id <= 0)) {
      // Nothing the TV could fetch (a file opened from another app).
      if (_songKey != null) link.send(TvTo.castStop);
      _songKey = null;
      return;
    }
    final ms = s.positionSeconds * 1000;
    final moved = ms != _seenMs;
    _seenMs = ms;
    final key = _keyOf(song);
    if (key != _songKey) {
      // Connecting greets a TV with its home screen: a song the phone merely has loaded (paused) does not take it over. (A computer
      // has no home screen, so it is told.)
      if (!_greeted && catalogue != null && !s.isPlaying) return;
      _greeted = true;
      _songKey = key;
      _told = (s.title, s.artist);
      _playing = s.isPlaying;
      _volume = s.volume;
      _speed = s.speed;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.cast, {
        ..._where(song),
        'title': s.title,
        'artist': s.artist,
        if (song.isUrl) 'artUrl': song.imageUrl else 'art': server.artAt(song.id),
        'durationMs': s.durationSeconds * 1000,
        'positionMs': ms,
        'playing': s.isPlaying,
        'volume': s.volume,
        'speed': s.speed,
        if (engine.fadingInMs > 0) 'fadeMs': engine.fadingInMs,
        ..._fades,
      });
      unawaited(_sendLyrics(song, key, s.durationSeconds));
      _sendQueue(force: true);
      _sendNext();
      return;
    }
    if (_told != (s.title, s.artist)) {
      _told = (s.title, s.artist);
      link.send(TvTo.castInfo, {'title': s.title, 'artist': s.artist});
    }
    // A jump is a new position: the same one, however late, is a player that stands still.
    final jumped = moved && (ms - _expectedMs()).abs() > 2500;
    if (s.isPlaying != _playing || s.volume != _volume || s.speed != _speed || jumped) {
      _playing = s.isPlaying;
      _volume = s.volume;
      _speed = s.speed;
      _refMs = ms;
      _refAt = DateTime.now();
      link.send(TvTo.castState, {'positionMs': ms, 'playing': s.isPlaying, 'volume': s.volume, 'speed': s.speed, ..._fades});
    }
    _sendQueue();
    _sendNext();
  }

  /// The words of a library song, for the TV to show big (internet songs have none to look up).
  Future<void> _sendLyrics(PlayableSong song, String key, int durationSeconds) async {
    if (song.isUrl) return;
    try {
      final found = stageLinesOf(await library.lyrics(song.id), durationSeconds);
      if (!_on || _songKey != key || found.lines.isEmpty) return;
      link.send(TvTo.castLyrics, {
        'timed': found.timed,
        'lines': [for (final l in found.lines) [l.startMs, l.text]],
      });
    } catch (e) {
      logProblem('sending the words', e);
      // No words: the TV shows the cover.
    }
  }

  /// The song that follows is got ready on the TV, so the change is quick.
  void _sendNext() {
    final next = engine.upcomingSong;
    if (next == null || (!next.isUrl && next.id <= 0)) return;
    final key = _keyOf(next);
    if (key == _readyKey) return;
    _readyKey = key;
    link.send(TvTo.castNext, _where(next));
  }

  /// Every few seconds the TV is told where the song is, so it does not drift away.
  void _resend() {
    if (!_on || _lent || _songKey == null) return;
    final s = engine.state;
    final clock = engine.clockMs;
    if (clock == null) return;
    final stuck = s.isPlaying && clock == _seenClock;
    _seenClock = s.isPlaying ? clock : null;
    if (stuck) {
      // Telling the old place again would pull the speaker back every few seconds.
      if (!_saidStuck) PlaybackLog.add('speaker: the song clock is not moving ($clock ms); the speaker is left to play on');
      _saidStuck = true;
      return;
    }
    _saidStuck = false;
    _playing = s.isPlaying;
    _refMs = s.positionSeconds * 1000;
    _refAt = DateTime.now();
    link.send(TvTo.castState, {'positionMs': _refMs, 'playing': s.isPlaying, 'volume': s.volume, 'speed': s.speed, ..._fades});
  }

  /// The line to the TV broke and is there again.
  void _cameBack(bool sendSong) {
    if (!_on) return;
    _seenClock = null;
    _sendSkin();
    if (_lent) return;
    if (!sendSong) {
      _resend();
      return;
    }
    _songKey = null;
    _readyKey = null;
    if (engine.currentSong == null) link.send(TvTo.castStop);
    _changed(engine.state);
  }

  /// What was pressed on the TV's remote.
  void _asked(Map<String, Object?> m) {
    // The TV's buttons are the karaoke screen's now.
    if (_lent && !const {'browse', 'list', 'search', 'typing'}.contains(m['what'])) return;
    if (karaoke?.hear(m) == true) return;
    if (m['t'] != TvFrom.ask) return;
    final s = engine.state;
    switch (m['what']) {
      case 'handBack':
        // The computer gives the sound back on purpose, so the music goes on here.
        unawaited(stop(pause: false));
      case 'toggle':
        unawaited(engine.toggle());
      case 'next':
        unawaited(engine.next());
      case 'previous':
        unawaited(engine.previous());
      case 'seekBack':
        unawaited(engine.seek((s.positionSeconds - 10).clamp(0, s.durationSeconds)));
      case 'seekForward':
        unawaited(engine.seek((s.positionSeconds + 10).clamp(0, s.durationSeconds)));
      case 'playItem':
        final id = (m['id'] as num?)?.toInt();
        if (id != null) unawaited(engine.playQueueItem(id));
      case 'shuffle':
        unawaited(engine.setShuffle(!engine.queueSnapshot().shuffle));
      case 'repeat':
        final mode = engine.queueSnapshot().repeat;
        unawaited(engine.setRepeatMode(mode == RepeatMode.off ? RepeatMode.queue : mode == RepeatMode.queue ? RepeatMode.one : RepeatMode.off));
      case 'browse':
        unawaited(_browse());
      case 'list':
        unawaited(_list('${m['kind']}', '${m['id']}', (m['offset'] as num?)?.toInt() ?? 0));
      case 'playAll':
        final c = catalogue;
        if (c != null) unawaited(c.playAll('${m['kind']}', '${m['id']}', startId: (m['startId'] as num?)?.toInt(), shuffle: m['shuffle'] == true).catchError((Object e) => logProblem('playing a list', e)));
      case 'queue':
        final c = catalogue;
        final id = (m['id'] as num?)?.toInt();
        if (c != null && id != null) unawaited(c.enqueue(id, next: m['next'] == true).catchError((Object e) => logProblem('adding to the queue', e)));
      case 'search':
        unawaited(_search((m['q'] as String?) ?? ''));
      case 'open':
        unawaited(_open(m['kind'] as String?, '${m['id']}'));
      case 'typing':
        onTyping?.call();
    }
  }

  Future<void> _browse() async {
    final c = catalogue;
    if (c == null || !_on) return;
    final rows = await c.home();
    if (_on) link.send(TvTo.catalogue, {'rows': rows});
  }

  Future<void> _list(String kind, String id, int offset) async {
    final c = catalogue;
    if (c == null || !_on) return;
    try {
      final page = await c.list(kind, id, offset);
      if (_on) link.send(TvTo.list, {'kind': kind, 'id': id, 'offset': offset, 'total': page.total, 'cards': page.cards});
    } catch (e) {
      logProblem('reading a list', e);
      // A list that cannot be read is shown empty.
      if (_on) link.send(TvTo.list, {'kind': kind, 'id': id, 'offset': offset, 'total': 0, 'cards': const <Object>[]});
    }
  }

  Future<void> _search(String q) async {
    final c = catalogue;
    if (c == null || !_on) return;
    final cards = await c.search(q);
    if (_on) link.send(TvTo.results, {'q': q, 'cards': cards});
  }

  Future<void> _open(String? kind, String id) async {
    final c = catalogue;
    if (c == null || !_on || kind == null) return;
    try {
      await c.open(kind, id);
    } catch (e) {
      logProblem('opening a card', e);
      // A card that is gone (a list deleted meanwhile): nothing happens.
    }
  }

  /// A Tube-oke list for the TV to play itself (the phone's own music waits).
  Future<void> playYt(String name, List<String> ids) async {
    if (!_on || _lent || ids.isEmpty) return;
    try {
      await engine.pause();
    } catch (e) {
      logProblem('pausing the music', e);
    }
    link.send(TvTo.ytPlay, {'name': name, 'ids': ids.take(tvMostVideos).toList()});
  }

  /// What the phone typed for the TV's search box.
  void typed(String q) => link.send(TvTo.searchText, {'q': q});

  /// The music comes back to this phone's speaker ([pause]: paused; by default as [pauseAtEnd] says).
  Future<void> stop({bool? pause}) async {
    if (!_on) return;
    _on = false;
    _timer?.cancel();
    await _states?.cancel();
    await _asks?.cancel();
    await _backs?.cancel();
    if (!link.isLost) link.send(TvTo.castStop);
    if (!link.isLost) link.send(TvTo.ytStop);
    if (karaoke != null && !link.isLost) link.send(TvTo.unload);
    karaoke?.close();
    if (pause ?? pauseAtEnd) {
      // Before the sound is given back, so none of it comes out here.
      try {
        await engine.pause();
      } catch (e) {
        logProblem('pausing the music', e);
      }
    }
    try {
      await engine.setSilent(false);
    } catch (e) {
      logProblem('giving the sound back', e);
    }
    await server.stop();
    await link.release();
  }
}
