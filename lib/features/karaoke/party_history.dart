/// What was sung at the parties, with its score, kept on the phone from one party to the next: the top scores, the latest ones
/// and the songs sung most come from it.
library;

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

const partyHistoryKey = 'party_history';

class SungSong {
  const SungSong({required this.at, required this.path, required this.title, required this.artist, required this.singer, this.score, this.votes = 0});

  final DateTime at;
  final String path;
  final String title;
  final String artist;
  final String singer;

  /// Null: it was not scored.
  final int? score;

  /// How many guests gave a score (0: the app made it up).
  final int votes;

  Map<String, Object?> toJson() => {'d': at.millisecondsSinceEpoch, 'p': path, 't': title, 'a': artist, 's': singer, if (score != null) 'v': score, if (votes > 0) 'g': votes};

  static SungSong? fromJson(Object? j) {
    if (j is! Map) return null;
    final d = j['d'], t = j['t'], s = j['s'], v = j['v'], g = j['g'];
    if (d is! int || t is! String || s is! String) return null;
    return SungSong(at: DateTime.fromMillisecondsSinceEpoch(d), path: '${j['p'] ?? ''}', title: t, artist: '${j['a'] ?? ''}', singer: s, score: v is int ? v : null, votes: g is int ? g : 0);
  }
}

class PartyHistory {
  PartyHistory({DateTime Function()? now}) : _now = now ?? DateTime.now {
    _open = this;
  }

  /// The history of the stage opened last.
  static PartyHistory? _open;

  final DateTime Function() _now;

  /// How many songs are kept.
  static const most = 1000;

  /// Everything sung, the oldest first.
  List<SungSong> get all => _all;
  List<SungSong> _all = [];
  Future<void>? _loading;

  static List<SungSong> _read(String? json) {
    try {
      return [
        for (final j in jsonDecode(json ?? '[]') as List)
          if (SungSong.fromJson(j) case final s?) s,
      ];
    } catch (_) {
      return [];
    }
  }

  static String _write(List<SungSong> songs) => jsonEncode([for (final s in songs.skip(max(0, songs.length - most))) s.toJson()]);

  Future<void> load() => _loading ??= () async {
        try {
          _all = _read((await SharedPreferences.getInstance()).getString(partyHistoryKey));
        } catch (_) {}
      }();

  Future<void> add({required String path, required String title, required String artist, required String singer, int? score, int votes = 0}) async {
    final s = SungSong(at: _now(), path: path, title: title, artist: artist, singer: singer, score: score, votes: votes);
    await load();
    _all.add(s);
    await _save();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(partyHistoryKey, _write(_all));
    } catch (_) {}
  }

  /// Every score and song sung is forgotten.
  Future<void> clear() async {
    await load();
    _all = [];
    await _save();
  }

  static Future<void> forgetAll() => (_open ?? PartyHistory()).clear();

  /// Two histories as one (a backup put back): nothing is lost and nothing is there twice.
  static String join(String? here, String? saved) {
    final byKey = {for (final s in [..._read(here), ..._read(saved)]) '${s.at.millisecondsSinceEpoch}|${s.singer}|${s.title}': s};
    return _write(byKey.values.toList()..sort((a, b) => a.at.compareTo(b.at)));
  }

  /// The best scores ever, one for each singer and song. [votedOnly]: only those given by guests.
  List<SungSong> top(int count, {bool votedOnly = false}) {
    final best = <String, SungSong>{};
    for (final s in _all) {
      if (s.score == null || (votedOnly && s.votes == 0)) continue;
      final key = '${s.singer.toLowerCase()}|${s.path}';
      final b = best[key];
      if (b == null || s.score! > b.score!) best[key] = s;
    }
    // The same score: who had it first stays above.
    final rows = best.values.toList()..sort((a, b) => a.score != b.score ? b.score!.compareTo(a.score!) : a.at.compareTo(b.at));
    return rows.take(count).toList();
  }

  /// What is special about a score just given (it is not in the history yet; null: nothing): the best of all, once there are a
  /// few to beat, or the singer's own best of this song.
  String? badgeFor({required String path, required String singer, required int score, int votes = 0, bool votedOnly = false}) {
    if (votedOnly && votes == 0) return null;
    final before = [for (final s in _all) if (s.score != null && (!votedOnly || s.votes > 0)) s];
    if (before.length >= 3 && before.every((s) => s.score! < score)) return 'NEW HIGH SCORE!';
    final own = before.where((s) => s.path == path && s.singer.toLowerCase() == singer.toLowerCase());
    return own.isNotEmpty && own.every((s) => s.score! < score) ? 'NEW BEST!' : null;
  }

  /// The scores given lately (within [within]), the last one first.
  List<SungSong> latest(int count, {Duration within = const Duration(hours: 12)}) {
    final from = _now().subtract(within);
    return [for (final s in _all.reversed) if (s.score != null && s.at.isAfter(from)) s].take(count).toList();
  }

  /// The songs sung most, with how many times (only those sung more than once).
  List<({SungSong song, int times})> mostSung(int count) {
    final times = <String, int>{};
    final last = <String, SungSong>{};
    for (final s in _all) {
      times[s.path] = (times[s.path] ?? 0) + 1;
      last[s.path] = s;
    }
    final rows = [for (final e in times.entries) if (e.value > 1) (song: last[e.key]!, times: e.value)]..sort((a, b) => a.times != b.times ? b.times.compareTo(a.times) : b.song.at.compareTo(a.song.at));
    return rows.take(count).toList();
  }

  /// The songs sung lately, the last one first, each once.
  List<String> recentPaths() => {for (final s in _all.reversed) s.path}.toList();
}
