import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/setlists/setlist_maker.dart';

/// A library of [n] songs by 40 artists: a third slow, a third mid, a third lively; some played, some skipped, some favourites.
List<SetlistSong> library(int n, {DateTime? now}) {
  final at = now ?? DateTime(2026, 12, 13);
  return [
    for (var i = 0; i < n; i++)
      SetlistSong(
        key: i,
        title: 'Song $i',
        artist: 'Artist ${i % 40}',
        seconds: 150 + (i * 37) % 180,
        energy: Energy.values[i % 3],
        plays: (i * 7) % 11,
        skips: i % 13 == 0 ? 6 : 0,
        favorite: i % 9 == 0,
        lastPlayed: (i * 7) % 11 == 0 ? null : at.subtract(Duration(days: (i * 3) % 200)),
        duet: i % 6 == 1,
        birit: i % 7 == 2,
        power: 60.0 + (i * 13) % 37,
      ),
  ];
}

void main() {
  final now = DateTime(2026, 12, 13);

  test('how lively a song is comes from its genre and title, else it is in the middle', () {
    expect(energyOf(genre: 'Hard Rock'), Energy.lively);
    expect(energyOf(genre: 'Dance/Electronic'), Energy.lively);
    expect(energyOf(genre: 'Soft Rock'), Energy.slow);
    expect(energyOf(genre: 'Classical'), Energy.slow);
    expect(energyOf(genre: 'Pop'), Energy.mid);
    expect(energyOf(genre: null), Energy.mid);
    expect(energyOf(genre: 'Rock', title: 'Wonderwall (Acoustic)'), Energy.slow);
    expect(energyOf(genre: 'Pop', title: 'Song (Club Mix)'), Energy.lively);
    expect(energyOfTempo(128), Energy.lively);
    expect(energyOfTempo(72), Energy.slow);
    expect(energyOfTempo(100), Energy.mid);
    expect(energyOfTempo(null), Energy.mid);
  });

  for (final kind in SetlistKind.values) {
    test('${kind.label}: about the time asked for, no song twice, no artist within 3 songs', () {
      final list = makeSetlist(kind, library(2000), random: Random(1), now: now, minutes: 50);
      expect(list, isNotEmpty);
      final minutes = lengthOf(list) / 60;
      expect(minutes, inInclusiveRange(45, 60));
      expect(list.map((s) => s.key).toSet().length, list.length);
      for (var i = 1; i < list.length; i++) {
        for (var j = max(0, i - 3); j < i; j++) {
          expect(list[j].artist == list[i].artist, isFalse, reason: 'songs $j and $i of ${kind.label}');
        }
      }
    });
  }

  test('Karaoke Night: lively openers and finale, never 3 slow songs in a row, the best known in the middle', () {
    final all = library(600);
    final list = makeSetlist(SetlistKind.karaokeNight, all, random: Random(3), now: now);
    expect(list.take(2).every((s) => s.energy == Energy.lively), isTrue);
    expect(list.last.energy, Energy.lively);
    for (var i = 2; i < list.length; i++) {
      expect([list[i - 2], list[i - 1], list[i]].every((s) => s.energy == Energy.slow), isFalse);
    }
    // The best known of the middle are nearer its middle than its ends.
    final middle = list.sublist(2, list.length - 1);
    final best = middle.indexOf(middle.reduce((a, b) => a.liked >= b.liked ? a : b));
    expect(best, inInclusiveRange(middle.length ~/ 5, middle.length - middle.length ~/ 5));
    // Not random: the energy goes up and down, with more lively than slow.
    final lively = list.where((s) => s.energy == Energy.lively).length;
    final slow = list.where((s) => s.energy == Energy.slow).length;
    expect(lively, greaterThanOrEqualTo(slow));
  });

  test('Warm Up rises from easy to lively, and holds only songs played before or favourites', () {
    final list = makeSetlist(SetlistKind.warmUp, library(800), random: Random(2), now: now);
    expect(list.every((s) => s.plays > 0 || s.favorite), isTrue);
    expect(list.every((s) => s.energy != Energy.slow), isTrue);
    expect(list.first.energy.index, lessThanOrEqualTo(list.last.energy.index));
  });

  test('Chill Session has no lively songs; New to You only songs never played or not for 2 months', () {
    final chill = makeSetlist(SetlistKind.chill, library(800), random: Random(2), now: now);
    expect(chill.any((s) => s.energy == Energy.lively), isFalse);
    final fresh = makeSetlist(SetlistKind.newToYou, library(800), random: Random(2), now: now);
    expect(fresh.every((s) => s.plays == 0 || s.lastPlayed!.isBefore(now.subtract(const Duration(days: 60)))), isTrue);
  });

  test('the karaoke Warm Up, Slow Songs and Not Sung Yet are made like the music ones, from the karaoke songs', () {
    expect(SetlistKind.of(karaoke: true), [SetlistKind.karaokeNight, SetlistKind.karaokeWarmUp, SetlistKind.slowSongs, SetlistKind.notSungYet, SetlistKind.duets, SetlistKind.birit]);
    expect(SetlistKind.of(karaoke: false), [SetlistKind.warmUp, SetlistKind.chill, SetlistKind.newToYou]);
    final songs = library(800);
    for (final (k, like) in [(SetlistKind.karaokeWarmUp, SetlistKind.warmUp), (SetlistKind.slowSongs, SetlistKind.chill), (SetlistKind.notSungYet, SetlistKind.newToYou)]) {
      expect(k.karaoke, isTrue);
      expect(k.rule, like);
      expect([for (final s in makeSetlist(k, songs, random: Random(2), now: now)) s.key], [for (final s in makeSetlist(like, songs, random: Random(2), now: now)) s.key], reason: k.name);
    }
  });

  test('Duets holds only duets; Birit only birit songs, from moderate to the hardest (near enough: a singer is kept apart)', () {
    final duets = makeSetlist(SetlistKind.duets, library(800), random: Random(2), now: now);
    expect(duets.every((s) => s.duet), isTrue);
    final birit = makeSetlist(SetlistKind.birit, library(800), random: Random(2), now: now);
    expect(birit.every((s) => s.birit), isTrue);
    final half = birit.length ~/ 2;
    double mean(Iterable<SetlistSong> l) => l.fold(0.0, (n, s) => n + s.power!) / l.length;
    expect(mean(birit.skip(half)), greaterThan(mean(birit.take(half))));
  });

  test('songs skipped more than played are left out', () {
    final all = library(800);
    for (final kind in SetlistKind.values) {
      final list = makeSetlist(kind, all, random: Random(5), now: now);
      expect(list.any((s) => s.skips >= 3 && s.skips > s.plays), isFalse, reason: kind.label);
    }
  });

  test('Regenerate gives another list by the same rules', () {
    final all = library(800);
    final a = makeSetlist(SetlistKind.karaokeNight, all, random: Random(1), now: now).map((s) => s.key).toList();
    final b = makeSetlist(SetlistKind.karaokeNight, all, random: Random(2), now: now).map((s) => s.key).toList();
    expect(a, isNot(b));
  });

  test('a small library gives what it has; an empty one nothing', () {
    expect(makeSetlist(SetlistKind.karaokeNight, const [], random: Random(1)), isEmpty);
    final three = library(3);
    expect(makeSetlist(SetlistKind.karaokeNight, three, random: Random(1), now: now).length, lessThanOrEqualTo(3));
  });

  test('fast with 2,000 songs', () {
    final all = library(2000);
    final watch = Stopwatch()..start();
    for (final kind in SetlistKind.values) {
      makeSetlist(kind, all, random: Random(9), now: now);
    }
    expect(watch.elapsedMilliseconds, lessThan(500));
  });

  test('spreading artists and breaking runs of slow songs keep every song', () {
    const a = SetlistSong(key: 1, title: 'a', artist: 'X', energy: Energy.slow);
    const b = SetlistSong(key: 2, title: 'b', artist: 'X', energy: Energy.slow);
    const c = SetlistSong(key: 3, title: 'c', artist: 'Y', energy: Energy.slow);
    const d = SetlistSong(key: 4, title: 'd', artist: 'Z', energy: Energy.lively);
    expect(spreadArtists([a, b, c, d], within: 1).map((s) => s.key), [1, 3, 2, 4]);
    expect(limitSlowRuns([a, b, c, d]).map((s) => s.key), [1, 2, 4, 3]);
    // Nothing else fits: left as it is.
    expect(spreadArtists([a, b]).map((s) => s.key), [1, 2]);
  });
}
