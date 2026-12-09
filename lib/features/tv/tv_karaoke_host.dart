/// Karaoke started from the TV's remote. The phone keeps the songs and the waiting list; the TV makes the sound (the song file is sent to
/// it, as when the phone's own karaoke screen sings on the TV). Used by [TvCastController]: it hands the karaoke asks over (see tv_protocol).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../karaoke/party_server.dart' show PartySong;
import 'cast_ports.dart';
import 'tv_protocol.dart';

class TvKaraokeHost {
  TvKaraokeHost({required this.link, required this.songs, required this.readBytes, this.pauseMusic, this.pageSize = 40});

  final CastLink link;

  /// Every song that can be sung.
  final List<PartySong> Function() songs;
  final Future<Uint8List> Function(String path) readBytes;

  /// Called before a song starts: the phone's own music must not play on.
  final Future<void> Function()? pauseMusic;
  final int pageSize;

  final List<PartySong> _waiting = [];
  PartySong? _now;
  Completer<void>? _loaded;
  bool _closed = false;

  /// The song was told to play (a `done` that arrives before that belongs to the song before).
  bool _started = false;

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
      if (_now != null && _started && m['done'] == true) unawaited(_next());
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
          }
        }
      case 'kstop':
        _waiting.clear();
        _now = null;
        _started = false;
      default:
        return false;
    }
    return true;
  }

  Future<void> _next() async {
    _now = null;
    _started = false;
    if (_waiting.isEmpty) {
      // The words stay on the TV until the person goes back; nothing more to send.
      return;
    }
    await sing(_waiting.removeAt(0));
  }

  /// Sends the song to the TV and starts it.
  Future<void> sing(PartySong song) async {
    try {
      await pauseMusic?.call();
    } catch (_) {}
    final bytes = await readBytes(song.path);
    if (_closed || link.isLost) return;
    final wait = Completer<void>();
    _loaded = wait;
    _now = song;
    _started = false;
    link.send(TvTo.load, {'bytes': base64.encode(bytes), 'title': song.title});
    try {
      await wait.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      _now = null;
      return;
    }
    if (_closed || _now != song) return;
    _started = true;
    link.send(TvTo.play);
  }

  void close() => _closed = true;
}
