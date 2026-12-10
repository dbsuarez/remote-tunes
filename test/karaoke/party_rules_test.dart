import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';

void main() {
  late KaraokeReservations res;
  late PartyRules rules;
  var clock = DateTime(2026, 12, 9, 20);

  setUp(() {
    clock = DateTime(2026, 12, 9, 20);
    res = KaraokeReservations();
    rules = PartyRules(reservations: res, now: () => clock, random: Random(3));
  });

  void sing(String who, {int? vote}) {
    rules.startSong(title: 'x', singer: who);
    if (vote != null) rules.vote('Judge', vote);
    rules.finishSong();
  }

  test('the leaderboard ranks singers by average score, then best, then songs sung', () {
    rules.addSinger('Zed');
    sing('Ann', vote: 90);
    sing('Ann', vote: 70);
    sing('Bob', vote: 85);
    sing('Cy', vote: 80);
    sing('Cy', vote: 90);
    final rows = rules.leaderboard();
    expect([for (final r in rows) r.name], ['Cy', 'Bob', 'Ann'], reason: 'Cy 85 and Bob 85: Cy has the better best');
    expect(rows.first.best, 90);
    expect(rows.first.average, 85);
    expect(rows.map((r) => r.name), isNot(contains('Zed')), reason: 'not scored');
  });

  group('fair queue', () {
    test('the one who sang least goes first, ties by the order asked', () {
      sing('Ann');
      sing('Ann');
      sing('Ben');
      res.reserve('a1', by: 'Ann');
      res.reserve('b1', by: 'Ben');
      res.reserve('c1', by: 'Cy');
      res.reserve('a2', by: 'Ann');
      expect(res.items, ['c1', 'b1', 'a1', 'a2']);
      expect(res.next, 'c1');
      expect(res.takeNext(), 'c1');
      expect(res.nowBy, 'Cy');
    });

    test('FIRST goes before everyone, in either queue', () {
      res.reserve('a1', by: 'Ann');
      res.reserveFirst('h1', by: 'Host');
      sing('Host');
      expect(res.items.first, 'h1');
      rules.setMode(QueueMode.normal);
      expect(res.items.first, 'h1');
    });

    test('the normal queue is strictly in the order asked', () {
      rules.setMode(QueueMode.normal);
      sing('Ann');
      res.reserve('a1', by: 'Ann');
      res.reserve('b1', by: 'Ben');
      expect(res.items, ['a1', 'b1']);
      res.moveUp(1);
      expect(res.items, ['b1', 'a1']);
    });

    test('a song taken out by place follows the order shown', () {
      sing('Ann');
      res.reserve('a1', by: 'Ann');
      res.reserve('b1', by: 'Ben');
      expect(res.items, ['b1', 'a1']);
      res.removeAt(0);
      expect(res.items, ['a1']);
    });
  });

  group('reserving', () {
    test('the limit holds a singer to so many waiting songs; -1 is no limit; the host is not held', () {
      rules.limit = 2;
      res.reserve('a1', by: 'Ann');
      res.reserve('a2', by: 'Ann');
      expect(rules.reserveProblem('Ann', 'a3'), contains('limit'));
      expect(rules.reserveProblem('Ben', 'b1'), isNull);
      expect(rules.reserveProblem('Host', 'h1', isHost: true), isNull);
      rules.limit = -1;
      expect(rules.reserveProblem('Ann', 'a3'), isNull);
    });

    test('the same song twice is turned away, with the right words', () {
      res.reserve('a1', by: 'Ann');
      expect(rules.reserveProblem('Ann', 'a1'), 'You have that song waiting already.');
      expect(rules.reserveProblem('Ben', 'a1'), 'Someone reserved that song already.');
    });

    test('the cooldown makes a singer wait after singing', () {
      rules.cooldown = 60;
      sing('Ann');
      expect(rules.reserveProblem('Ann', 'a1'), contains('60 more seconds'));
      clock = clock.add(const Duration(seconds: 45));
      expect(rules.reserveProblem('Ann', 'a1'), contains('15 more seconds'));
      clock = clock.add(const Duration(seconds: 15));
      expect(rules.reserveProblem('Ann', 'a1'), isNull);
    });
  });

  group('scoring', () {
    test('the score is the average of the guests, and the singer cannot score themselves', () {
      rules.startSong(title: 'Song', singer: 'Ann');
      expect(rules.vote('Ann', 100), isNotNull);
      expect(rules.vote('Ben', 90), isNull);
      expect(rules.vote('Cy', 80), isNull);
      expect(rules.vote('Ben', 100), isNull, reason: 'a guest may change their score');
      final r = rules.finishSong()!;
      expect(r.score, 90);
      expect(r.votes, 2);
      expect(r.auto, isFalse);
      expect(r.tier.title, 'AMAZING');
      expect(rules.singers['Ann']!.sung, 1);
      expect(rules.singers['Ann']!.scores, [90]);
      expect(rules.lastResult, same(r));
    });

    test('no votes: an automatic score that follows how much of the song was sung through (80 to 99 for all of it), or none when that is off', () {
      rules.startSong(title: 'Song', singer: 'Ann');
      final r = rules.finishSong()!;
      expect(r.auto, isTrue);
      expect(r.score, inInclusiveRange(80, 99));
      rules.startSong(title: 'Song', singer: 'Ann');
      expect(rules.finishSong(stay: 0.5)!.score, inInclusiveRange(60, 79));
      rules.startSong(title: 'Song', singer: 'Ann');
      expect(rules.finishSong(stay: 0)!.score, inInclusiveRange(40, 59));
      rules.autoScore = false;
      rules.startSong(title: 'Song', singer: 'Ann');
      expect(rules.finishSong(), isNull);
      rules.scoring = false;
      rules.startSong(title: 'Song', singer: 'Ann');
      rules.autoScore = true;
      expect(rules.finishSong(), isNull);
    });

    test('a song stopped half way does not count as sung', () {
      rules.startSong(title: 'Song', singer: 'Ann');
      rules.cancelSong();
      expect(rules.singers['Ann']!.sung, 0);
      expect(rules.finishSong(), isNull);
    });

    test('the tiers', () {
      expect({for (final n in [100, 95, 94, 90, 85, 80, 79, 70, 65, 60, 59, 0]) n: tierOf(n).title}, {
        100: 'PERFECT', 95: 'PERFECT', 94: 'AMAZING', 90: 'AMAZING', 85: 'GREAT JOB', 80: 'GREAT JOB', 79: 'NICE ONE', 70: 'NICE ONE', 65: 'GOOD TRY', 60: 'GOOD TRY', 59: 'KEEP SINGING', 0: 'KEEP SINGING',
      });
    });
  });
}
