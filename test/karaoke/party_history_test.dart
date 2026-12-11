import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_history.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var now = DateTime(2026, 12, 1);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 1);
  });

  Future<void> sing(PartyHistory h, String singer, String title, int? score, {int votes = 0}) {
    now = now.add(const Duration(minutes: 5));
    return h.add(path: '/$title', title: title, artist: 'A', singer: singer, score: score, votes: votes);
  }

  test('the top scores are kept, one for each singer and song, the first above on the same score', () async {
    final h = PartyHistory(now: () => now);
    await sing(h, 'Ana', 'One', 80);
    await sing(h, 'ana', 'One', 95);
    await sing(h, 'Ben', 'One', 95);
    await sing(h, 'Ben', 'Two', 99, votes: 2);
    await sing(h, 'Cy', 'Two', null);
    final later = PartyHistory(now: () => now);
    await later.load();
    expect([for (final s in later.top(10)) (s.singer, s.score)], [('Ben', 99), ('ana', 95), ('Ben', 95)]);
    expect(later.top(10, votedOnly: true).single.title, 'Two');
    expect(later.latest(2).map((s) => s.title), ['Two', 'One'], reason: 'the one without a score is not there');
    expect([for (final m in later.mostSung(5)) (m.song.title, m.times)], [('One', 3), ('Two', 2)]);
    expect(later.recentPaths(), ['/Two', '/One']);
    now = now.add(const Duration(days: 1));
    expect(later.latest(5), isEmpty, reason: 'that was another party');
    await PartyHistory.forgetAll();
    expect(later.top(5), isEmpty);
  });

  test('a backup put back joins the scores, and a broken list is no harm', () async {
    final h = PartyHistory(now: () => now);
    await sing(h, 'Ana', 'One', 80);
    final p = await SharedPreferences.getInstance();
    final saved = p.getString(partyHistoryKey);
    await sing(h, 'Ben', 'Two', 90);
    await p.setString(partyHistoryKey, PartyHistory.join(p.getString(partyHistoryKey), saved));
    final back = PartyHistory();
    await back.load();
    expect(back.all.length, 2);
    await p.setString(partyHistoryKey, 'broken');
    final broken = PartyHistory();
    await broken.load();
    expect(broken.all, isEmpty);
  });

  test('a new best is one that beats what is kept', () async {
    SharedPreferences.setMockInitialValues({});
    final h = PartyHistory();
    await h.load();
    String? badge(String who, String path, int score, {int votes = 0, bool votedOnly = false}) => h.badgeFor(path: path, singer: who, score: score, votes: votes, votedOnly: votedOnly);
    Future<void> sung(String who, String path, int score, {int votes = 0}) => h.add(path: path, title: path, artist: '', singer: who, score: score, votes: votes);
    expect(badge('Ana', 'a', 99), isNull, reason: 'nothing to beat yet');
    await sung('Ana', 'a', 70);
    expect(badge('ana', 'a', 80), 'NEW BEST!');
    expect(badge('Ana', 'a', 70), isNull, reason: 'the same is not better');
    expect(badge('Ben', 'a', 80), isNull, reason: 'their first time');
    await sung('Ben', 'b', 90);
    await sung('Ben', 'c', 60, votes: 2);
    expect(badge('Ana', 'a', 85), 'NEW BEST!');
    expect(badge('Cho', 'd', 91), 'NEW HIGH SCORE!');
    expect(badge('Ben', 'c', 65, votedOnly: true), isNull, reason: 'the app made it up');
    expect(badge('Ben', 'c', 65, votes: 1, votedOnly: true), 'NEW BEST!');
  });
}
