/// The party recap: when the host ends the party, the night in one screen on the phone and the TV. How many songs and singers,
/// the star of the night (best average), the best song, who sang the most, the song sung most, and the singers ranked. The last
/// one is kept, to be seen again later.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'party_history.dart';
import 'party_panels.dart' show partyPink, partyTheme;
import 'party_texts.dart';

const partyRecapKey = 'party_recap_last';

class PartyRecap {
  const PartyRecap({
    required this.at,
    required this.songs,
    required this.singers,
    required this.minutes,
    this.star,
    this.best,
    this.most,
    this.favourite,
    this.ranks = const [],
  });

  /// When the party ended.
  final DateTime at;
  final int songs;
  final int singers;

  /// How long the party went on (0: under a minute).
  final int minutes;

  /// The best average score (null: nobody was scored).
  final ({String name, int average})? star;

  /// The best single song.
  final ({String singer, String title, int score})? best;

  /// Who sang the most (null: nobody sang twice, so nobody stands out).
  final ({String name, int songs})? most;

  /// A song sung more than once tonight.
  final ({String title, int times})? favourite;

  /// The singers ranked by their average score.
  final List<({String name, int sung, int best, int average})> ranks;

  /// Works out the night from what was sung [tonight] (the oldest first) and the scores of [ranks].
  static PartyRecap of(List<SungSong> tonight, List<({String name, int sung, int best, int average})> ranks, {required DateTime from, required DateTime to}) {
    final bySinger = <String, int>{};
    final names = <String, String>{};
    final byTitle = <String, int>{};
    final titles = <String, String>{};
    SungSong? top;
    for (final s in tonight) {
      final key = s.singer.toLowerCase();
      bySinger[key] = (bySinger[key] ?? 0) + 1;
      names.putIfAbsent(key, () => s.singer);
      final song = s.path.isEmpty ? s.title.toLowerCase() : s.path;
      byTitle[song] = (byTitle[song] ?? 0) + 1;
      titles[song] = s.title;
      // The same score: who had it first keeps it.
      if (s.score != null && (top == null || s.score! > top.score!)) top = s;
    }
    ({String name, int songs})? most;
    final counts = bySinger.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (counts.isNotEmpty && counts.first.value > 1 && (counts.length == 1 || counts[1].value < counts.first.value)) {
      most = (name: names[counts.first.key]!, songs: counts.first.value);
    }
    ({String title, int times})? favourite;
    final sung = byTitle.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (sung.isNotEmpty && sung.first.value > 1) favourite = (title: titles[sung.first.key]!, times: sung.first.value);
    return PartyRecap(
      at: to,
      songs: tonight.length,
      singers: bySinger.length,
      minutes: to.difference(from).inMinutes.clamp(0, 24 * 60),
      star: ranks.isEmpty ? null : (name: ranks.first.name, average: ranks.first.average),
      best: top == null ? null : (singer: top.singer, title: top.title, score: top.score!),
      most: most,
      favourite: favourite,
      ranks: ranks,
    );
  }

  Map<String, Object?> toJson() => {
        'at': at.millisecondsSinceEpoch,
        'songs': songs,
        'singers': singers,
        'minutes': minutes,
        if (star case final s?) 'star': {'name': s.name, 'average': s.average},
        if (best case final b?) 'best': {'singer': b.singer, 'title': b.title, 'score': b.score},
        if (most case final m?) 'most': {'name': m.name, 'songs': m.songs},
        if (favourite case final f?) 'favourite': {'title': f.title, 'times': f.times},
        'ranks': [for (final r in ranks) {'name': r.name, 'sung': r.sung, 'best': r.best, 'average': r.average}],
      };

  static PartyRecap? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    String t(Object? v) => v is String ? v : '';
    Map? m(Object? v) => v is Map ? v : null;
    final star = m(j['star']), best = m(j['best']), most = m(j['most']), fav = m(j['favourite']);
    return PartyRecap(
      at: DateTime.fromMillisecondsSinceEpoch(n(j['at'])),
      songs: n(j['songs']),
      singers: n(j['singers']),
      minutes: n(j['minutes']),
      star: star == null ? null : (name: t(star['name']), average: n(star['average'])),
      best: best == null ? null : (singer: t(best['singer']), title: t(best['title']), score: n(best['score'])),
      most: most == null ? null : (name: t(most['name']), songs: n(most['songs'])),
      favourite: fav == null ? null : (title: t(fav['title']), times: n(fav['times'])),
      ranks: [
        for (final r in j['ranks'] is List ? j['ranks'] as List : const [])
          if (r is Map) (name: t(r['name']), sung: n(r['sung']), best: n(r['best']), average: n(r['average'])),
      ],
    );
  }

  /// Kept as the last party's recap.
  Future<void> save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(partyRecapKey, jsonEncode(toJson()));
    } catch (_) {}
  }

  /// The last party's recap (null: none yet).
  static Future<PartyRecap?> last() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(partyRecapKey);
      return s == null ? null : fromJson(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  /// "12 songs • 5 singers • 2 h 10 min".
  String get line {
    String plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    final time = minutes < 1
        ? ''
        : minutes < 60
            ? ' • $minutes min'
            : ' • ${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${minutes % 60} min'}';
    return '${plural(songs, 'song')} • ${plural(singers, 'singer')}$time';
  }
}

/// The recap as drawn on the phone and (made larger) on the TV: 960 by 540 points.
class PartyRecapView extends StatelessWidget {
  const PartyRecapView({super.key, required this.recap, this.title});

  final PartyRecap recap;
  /// (The usual: PARTY RECAP.)
  final String? title;

  static const _gold = Color(0xFFFFC107);
  static const _medals = [Color(0xFFFFC107), Color(0xFFB0BEC5), Color(0xFFCD7F32)];

  @override
  Widget build(BuildContext context) {
    final r = recap;
    final awards = <Widget>[
      if (r.star case final s?) _award(const Key('recap-star'), Icons.star_rounded, partyText('recap_star'), s.name, partyText('recap_star_line', {'average': s.average})),
      if (r.best case final b?) _award(const Key('recap-best'), Icons.emoji_events_rounded, partyText('recap_best'), '${b.score}', '${b.singer} • ${b.title}'),
      if (r.most case final m?) _award(const Key('recap-most'), Icons.mic_rounded, partyText('recap_most'), m.name, partyText('recap_most_line', {'songs': m.songs})),
      if (r.favourite case final f?) _award(const Key('recap-favourite'), Icons.favorite_rounded, partyText('recap_favourite'), f.title, partyText('recap_favourite_line', {'times': f.times})),
    ];
    return SizedBox(
      width: 960,
      height: 540,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 28, 36, 24),
        child: Column(
          children: [
            Text(title ?? partyText('recap_title'), style: const TextStyle(color: partyPink, fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 6, shadows: [Shadow(blurRadius: 10)])),
            const SizedBox(height: 4),
            Text(r.line, key: const Key('recap-line'), style: const TextStyle(color: Colors.white70, fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 20),
            if (awards.isNotEmpty)
              Row(
                children: [
                  for (var i = 0; i < awards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    Expanded(child: awards[i]),
                  ],
                ],
              ),
            const SizedBox(height: 18),
            Expanded(
              child: r.ranks.isEmpty
                  ? Center(child: Text(partyText('recap_thanks'), style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)))
                  // Five singers fit; long names or large letters shrink rather than spill.
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 888,
                        child: Column(
                      children: [
                        for (final (i, row) in r.ranks.take(5).indexed)
                          Padding(
                            key: ValueKey('recap-rank-${row.name}'),
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                SizedBox(width: 44, child: Text('${i + 1}', style: TextStyle(color: i < 3 ? _medals[i] : Colors.white54, fontSize: 24, fontWeight: FontWeight.w900))),
                                Expanded(child: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
                                Text('${row.sung} song${row.sung == 1 ? '' : 's'} • best ${row.best}   ', style: const TextStyle(color: Colors.white54, fontSize: 16)),
                                SizedBox(width: 60, child: Text('${row.average}', textAlign: TextAlign.right, style: const TextStyle(color: partyPink, fontSize: 28, fontWeight: FontWeight.w900))),
                              ],
                            ),
                          ),
                      ],
                    ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _award(Key key, IconData icon, String heading, String big, String small) => Container(
        key: key,
        height: 136,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _gold.withValues(alpha: 0.5), width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: _gold, size: 20),
              const SizedBox(width: 6),
              Flexible(child: Text(heading, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _gold, fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 1.5))),
            ]),
            const SizedBox(height: 8),
            Text(big, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(small, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 15)),
          ],
        ),
      );
}

/// The recap over the whole phone screen; a tap or Back closes it.
Future<void> showPartyRecap(BuildContext context, PartyRecap recap, {String? title}) => showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: Dialog.fullscreen(
          backgroundColor: const Color(0xFF0B0B14),
          child: SafeArea(
            child: GestureDetector(
              key: const Key('recap-close'),
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(ctx),
              child: Column(
                children: [
                  Expanded(child: FittedBox(child: PartyRecapView(key: const Key('party-recap'), recap: recap, title: title))),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(partyText('recap_close'), style: TextStyle(color: Colors.white38, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

/// The last party's recap, or a note that there is none yet.
Future<void> showLastPartyRecap(BuildContext context) async {
  final r = await PartyRecap.last();
  if (!context.mounted) return;
  if (r == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('No party has ended yet.')));
    return;
  }
  await showPartyRecap(context, r, title: partyText('recap_last'));
}
