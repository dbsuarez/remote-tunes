/// Karaoke started from the TV's remote. The phone keeps the songs and the waiting list; the TV makes the sound (the song file is sent to
/// it, as when the phone's own karaoke screen sings on the TV). Used by [TvCastController]: it hands the karaoke asks over (see tv_protocol).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../karaoke/lyric_look.dart';
import '../karaoke/party_server.dart' show PartySong;
import 'cast_ports.dart';
import 'tv_protocol.dart';
import 'tv_log.dart';

class TvKaraokeHost {
  TvKaraokeHost({required this.link, required this.songs, required this.readBytes, this.pauseMusic, this.pageSize = 40, this.videos, this.bgvAt, this.bgvSettings, this.look, Random? random}) : _random = random ?? Random();

  final CastLink link;

  /// Every song that can be sung.
  final List<PartySong> Function() songs;
  final Future<Uint8List> Function(String path) readBytes;

  /// Called before a song starts: the phone's own music must not play on.
  final Future<void> Function()? pauseMusic;
  final int pageSize;

  /// The phone's background videos, where the TV can get one from (the address part, port and key), and how the owner wants them to
  /// reach the TV (see `tvBgvSettings`). Without these the TV keeps its own background.
  final List<String> Function()? videos;
  final Map<String, Object?> Function(String path)? bgvAt;
  final Future<({bool use, bool send})> Function()? bgvSettings;

  /// How the TV shows the words (see `tvLook`).
  final Future<Map<String, Object?>> Function()? look;
  final Random _random;
  String? _lastVideo;

  final List<PartySong> _waiting = [];
  PartySong? _now;
  Completer<void>? _loaded;
  bool _closed = false;

  /// The song was told to play (a `done` that arrives before that belongs to the song before).
  bool _started = false;
  DateTime _startedAt = DateTime.now();
  bool _heardIt = false;

  PartySong? get now => _now;
  List<PartySong> get waiting => List.unmodifiable(_waiting);

  /// Songs matching [q]: a number (the songs whose number starts so) or words (all of them in the title or the artist).
  List<PartySong> find(String q) {
    final all = [...songs()]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final text = q.trim().toLowerCase();
    if (text.isEmpty) return all;
    if (RegExp(r'^\d+$').hasMatch(text)) {
      final t = text.replaceFirst(RegExp(r'^0+'), '');
      return t.isEmpty ? all : [for (final s in all) if (s.number.toString().startsWith(t)) s];
    }
    final words = text.split(RegExp(r'\s+'));
    return [for (final s in all) if (words.every((w) => '${s.title} ${s.artist}'.toLowerCase().contains(w))) s];
  }

  void _list(String q, int offset) {
    final found = find(q);
    final page = found.skip(offset).take(pageSize);
    link.send(TvTo.list, {
      'kind': 'karaoke',
      'id': q,
      'offset': offset,
      'total': found.length,
      'cards': [for (final s in page) {'kind': 'ksong', 'id': '${s.number}', 't': s.title, 'sub': s.artist.isEmpty ? _pad(s.number) : '${_pad(s.number)}  –  ${s.artist}'}],
    });
  }

  static String _pad(int n) => n.toString().padLeft(6, '0');

  PartySong? _byNumber(Object? id) {
    final n = int.tryParse('$id');
    if (n == null) return null;
    for (final s in songs()) {
      if (s.number == n) return s;
    }
    return null;
  }

  /// One message of the TV (`TvFrom.ask`, `TvFrom.state`); true when it was karaoke's.
  bool hear(Map<String, Object?> m) {
    if (_closed) return false;
    if (m['t'] == TvFrom.loaded) {
      _loaded?.complete();
      _loaded = null;
      return true;
    }
    if (m['t'] == TvFrom.state) {
      if (_now == null || !_started) return false;
      // Just after it started, "done" may still be said of the song before.
      if (m['done'] != true) {
        _heardIt = true;
      } else if (_heardIt || DateTime.now().difference(_startedAt) > const Duration(seconds: 3)) {
        unawaited(_next());
      }
      return false;
    }
    if (m['t'] != TvFrom.ask) return false;
    switch (m['what']) {
      case 'klist':
        _list('${m['q'] ?? ''}', (m['offset'] as num?)?.toInt() ?? 0);
      case 'kplay':
        final s = _byNumber(m['id']);
        if (s != null) unawaited(sing(s));
      case 'kreserve':
        final s = _byNumber(m['id']);
        if (s != null) {
          if (_now == null) {
            unawaited(sing(s));
          } else {
            _waiting.add(s);
            _tellQueue();
          }
        }
      case 'kstop':
        drop();
      default:
        return false;
    }
    return true;
  }

  /// Nothing sings and nothing waits any more (the phone's own karaoke screen takes the TV).
  void drop() {
    _waiting.clear();
    _now = null;
    _started = false;
    _tellQueue();
  }

  Future<void> _next() async {
    _now = null;
    _started = false;
    if (_waiting.isEmpty) {
      // The words stay on the TV until the person goes back; nothing more to send.
      _tellQueue();
      return;
    }
    await sing(_waiting.removeAt(0));
  }

  /// Sends the song to the TV and starts it.
  Future<void> sing(PartySong song) async {
    try {
      await pauseMusic?.call();
    } catch (e) {
      logProblem('pausing the music', e);
    }
    await _tellBackground();
    final bytes = await readBytes(song.path);
    await LyricLook.nextSong();
    final shown = await look?.call();
    if (_closed || link.isLost) return;
    final wait = Completer<void>();
    _loaded = wait;
    _now = song;
    _started = false;
    _tellQueue();
    link.send(TvTo.load, {'bytes': base64.encode(bytes), 'title': song.title, 'artist': song.artist, if (shown != null) 'look': shown});
    try {
      await wait.future.timeout(const Duration(seconds: 30));
    } catch (e) {
      logProblem('the TV loading the song', e);
      _now = null;
      _tellQueue();
      return;
    }
    if (_closed || _now != song) return;
    _started = true;
    _heardIt = false;
    _startedAt = DateTime.now();
    link.send(TvTo.play);
  }

  static String _line(PartySong s) => '${_pad(s.number)}  –  ${s.title}${s.artist.isEmpty ? '' : '  –  ${s.artist}'}';

  /// What is singing and what waits, for the TV to show.
  void _tellQueue() {
    if (_closed || link.isLost) return;
    link.send(TvTo.kqueue, {'now': _now == null ? null : _line(_now!), 'next': [for (final s in _waiting) _line(s)]});
  }

  /// A different video behind each song's words (none when the owner turned it off or there are none: the TV's own background).
  Future<void> _tellBackground() async {
    final list = videos, at = bgvAt;
    if (list == null || at == null) return;
    try {
      final set = await (bgvSettings?.call() ?? Future.value((use: true, send: false)));
      final all = list();
      if (!set.use || all.isEmpty) {
        link.send(TvTo.bgv, const {});
        return;
      }
      final others = all.where((v) => v != _lastVideo).toList();
      final pick = (others.isEmpty ? all : others)[_random.nextInt(others.isEmpty ? all.length : others.length)];
      _lastVideo = pick;
      var size = 0;
      try {
        size = await File(pick).length();
      } catch (_) {}
      link.send(TvTo.bgv, {...at(pick), 'name': pick.split(RegExp(r'[\/]')).last, 'size': size, 'send': set.send});
    } catch (e) {
      logProblem('sending the background video', e);
      // The song goes on without a video.
    }
  }

  void close() => _closed = true;
}
