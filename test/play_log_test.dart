import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/data/repositories/settings_repository.dart';
import 'package:remote_tunes/features/insights/insights_data.dart';
import 'package:remote_tunes/features/insights/insights_screen.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';
import 'package:remote_tunes/features/settings/settings_screen.dart';
import 'package:remote_tunes/providers/providers.dart';

import 'helpers/fake_audio_backend.dart';

typedef _Event = ({int id, int heard, String outcome});

PlayableSong song(int id, {int duration = 200}) => PlayableSong(
      id: id,
      title: 'S$id',
      artist: 'A',
      album: 'B',
      filePath: '/m/$id.mp3',
      durationSeconds: duration,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the engine writes one event per song played', () {
    late FakeAudioBackend backend;
    late QueuePlaybackEngine engine;
    late List<_Event> events;
    late List<DateTime> starts;

    setUp(() {
      backend = FakeAudioBackend();
      events = [];
      starts = [];
      engine = QueuePlaybackEngine(
        backend: backend,
        fileExists: (_) => true,
        onSongEnded: (id, at, heard, outcome) {
          starts.add(at);
          events.add((id: id, heard: heard, outcome: outcome));
        },
      );
    });
    tearDown(() => engine.dispose());

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    Future<void> listen(double seconds) async {
      var t = 0.0;
      while (t < seconds) {
        t += 0.5;
        backend.emitPosition(Duration(milliseconds: (t * 1000).round()));
        await Future<void>.delayed(Duration.zero);
      }
      await settle();
    }

    test('a quick next is a skip, with the seconds that were heard', () async {
      await engine.playSongs([song(1), song(2)]);
      await settle();
      await listen(5);
      await engine.next();
      expect(events.single.id, 1);
      expect(events.single.outcome, 'skipped');
      expect(events.single.heard, inInclusiveRange(4, 5));
      expect(starts.single.isAfter(DateTime.now().subtract(const Duration(minutes: 1))), isTrue);
    });

    test('moving on after a long listen is "stopped", and a song played to its end is "finished"',
        () async {
      await engine.playSongs([song(1), song(2, duration: 20), song(3)]);
      await settle();
      await listen(45);
      await engine.next();
      expect(events.last.outcome, 'stopped');
      expect(events.last.heard, inInclusiveRange(44, 45));
      await listen(20);
      backend.emitCompleted();
      await settle();
      expect(events.last.id, 2);
      expect(events.last.outcome, 'finished');
    });

    test('a link (not in the library) is never logged', () async {
      await engine.playSongs([
        PlayableSong.stream(url: 'https://x/1.mp3', title: 'L', artist: 'A', album: 'B'),
        song(2),
      ]);
      await settle();
      await listen(3);
      await engine.next();
      expect(events, isEmpty);
    });
  });

  group('the log and what it says', () {
    late AppDatabase db;
    late LibraryRepository repo;
    final now = DateTime(2026, 11, 25, 12);

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = LibraryRepository(db);
    });
    tearDown(() => db.close());

    Future<int> add(String t, String artist, String genre) async {
      final id = await repo.addSong(
          title: t, artist: artist, album: 'Al', filePath: '/m/$t.mp3', durationSeconds: 200);
      await db.customUpdate("UPDATE songs SET genre = '$genre' WHERE id = $id", updates: {db.songs});
      return id;
    }

    test('the table exists in a new database, can be counted and cleared', () async {
      expect(await repo.playEventCount(), 0);
      await repo.recordPlayEvent(1, now, 120, 'finished');
      await repo.recordPlayEvent(1, now, -5, 'skipped');
      expect(await repo.playEventCount(), 2);
      expect(await repo.clearPlayEvents(), 2);
      expect(await repo.playEventCount(), 0);
    });

    test('with nothing logged there is nothing to say', () async {
      await add('A', 'Ann', 'Rock');
      final l = await loadListening(db, ListenPeriod.week, now: now);
      expect((l.recorded, l.isEmpty), (false, true));
    });

    Future<(int, int)> history() async {
      final a = await add('A', 'Ann', 'Rock');
      final b = await add('B', 'Bob', 'Jazz');
      Future<void> ev(int id, DateTime at, int heard, String how) => repo.recordPlayEvent(id, at, heard, how);
      await ev(a, now.subtract(const Duration(hours: 2)), 200, 'finished');
      await ev(a, now.subtract(const Duration(days: 1)), 600, 'finished');
      await ev(b, now.subtract(const Duration(days: 1)), 10, 'skipped');
      await ev(b, now.subtract(const Duration(days: 10)), 300, 'stopped');
      await ev(a, now.subtract(const Duration(days: 40)), 1200, 'finished');
      return (a, b);
    }

    test('seven days: the totals, the week before, days, hours and the lists', () async {
      final (a, b) = await history();
      final l = await loadListening(db, ListenPeriod.week, now: now);
      expect((l.plays, l.seconds, l.finished, l.skippedPlays), (3, 810, 2, 1));
      expect(l.previousSeconds, 300);
      expect(l.buckets, hasLength(7));
      expect((l.buckets.last.axis, l.buckets.last.name, l.buckets.last.seconds), ('Wed', 'Wed 25 Nov', 200));
      expect(l.buckets[5].plays, 2);
      expect(l.secondsByHour[10], 200);
      expect(l.secondsByHour[12], 610);
      expect(l.genres.map((g) => (g.label, g.value)), [('Rock', 800), ('Jazz', 10)]);
      expect(l.genreOrder, ['rock', 'jazz']);
      expect(l.topSongs.map((s) => (s.label, s.value)), [('A', 2), ('B', 1)]);
      expect(l.topSongs.first.ids, [a]);
      expect(l.topArtists.map((e) => e.label), ['Ann', 'Bob']);
      expect(l.skippedSongs.single.ids, [b]);
      expect(l.recent.map((e) => e.label), ['A', 'B']);
    });

    test('longer stretches: days, months, and years once there is a lot', () async {
      await history();
      final month = await loadListening(db, ListenPeriod.month, now: now);
      expect((month.plays, month.buckets.length, month.previousSeconds), (4, 30, 1200));
      final year = await loadListening(db, ListenPeriod.year, now: now);
      expect((year.plays, year.buckets.length), (5, 12));
      expect(year.buckets.last.name, 'Nov 2026');
      var all = await loadListening(db, ListenPeriod.all, now: now);
      expect(all.previousSeconds, isNull);
      expect(all.buckets.map((e) => e.name), ['Oct 2026', 'Nov 2026']);
      await repo.recordPlayEvent(1, DateTime(2023, 5, 1), 60, 'finished');
      all = await loadListening(db, ListenPeriod.all, now: now);
      expect(all.buckets.map((e) => e.axis), ['2023', '2024', '2025', '2026']);
      expect(all.buckets.first.seconds, 60);
    });

    test('a song that left the library still counts for time, but is not listed', () async {
      final (a, _) = await history();
      await db.customUpdate('DELETE FROM songs WHERE id = $a', updates: {db.songs});
      final l = await loadListening(db, ListenPeriod.week, now: now);
      expect(l.seconds, 810);
      expect(l.topSongs.map((s) => s.label), ['B']);
      expect(l.genres.map((g) => g.label), ['Jazz']);
    });

    test('the history stays when the song is removed from the library', () async {
      final a = await add('A', 'Ann', 'Rock');
      await repo.recordPlayEvent(a, now, 100, 'finished');
      await db.customUpdate('DELETE FROM songs WHERE id = $a', updates: {db.songs});
      expect(await repo.playEventCount(), 1);
      expect((await loadInsights(db, now: now)).isEmpty, isTrue);
    });
  });

  group('the listening tab', () {
    var chosen = ListenPeriod.week;

    Future<void> show(WidgetTester tester, ListeningInsights? l, {Size size = const Size(500, 4000)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListeningView(period: ListenPeriod.week, onPeriod: (p) => chosen = p, listening: l, onPlay: (_, [__]) {}),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));
    }

    final full = ListeningInsights(
      recorded: true,
      seconds: 90 * 60,
      plays: 3,
      finished: 3,
      skippedPlays: 1,
      previousSeconds: 60 * 60,
      buckets: [for (var i = 1; i <= 30; i++) ListenBucket('$i', '$i Nov', i == 25 ? 5400 : 0, i == 25 ? 3 : 0)],
      secondsByHour: [for (var h = 0; h < 24; h++) h == 21 ? 5400 : 0],
      genres: const [InsightItem('Rock', 1800, ids: [1])],
      genreOrder: const ['rock'],
      topSongs: const [InsightItem('A very long song title that goes on and on and on', 2, detail: 'Ann', ids: [1])],
      topArtists: const [InsightItem('Ann', 1800, ids: [1])],
    );

    testWidgets('says the log starts now when it is empty', (tester) async {
      await show(tester, const ListeningInsights());
      expect(find.textContaining('Nothing recorded yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('period-week')), findsNothing);
    });

    testWidgets('a quiet stretch can be changed', (tester) async {
      await show(tester, const ListeningInsights(recorded: true));
      expect(find.textContaining('Nothing played in this time'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('period-all')));
      expect(chosen, ListenPeriod.all);
    });

    testWidgets('shows the time, how it compares, the charts and the lists', (tester) async {
      await show(tester, full);
      expect(find.text('1 h 30 min'), findsOneWidget);
      expect(find.text('3 plays · 75% played to the end'), findsOneWidget);
      expect(find.text('50% more than the 7 days before'), findsOneWidget);
      expect(find.byKey(const Key('chart-time')), findsOneWidget);
      expect(find.byKey(const Key('chart-hours')), findsOneWidget);
      expect(find.text('Most from around 9 PM.'), findsOneWidget);
      expect(find.byKey(const Key('chart-genres')), findsOneWidget);
      expect(find.text('30 min · 100%'), findsOneWidget);
      expect(find.text('2 plays'), findsOneWidget);
      expect(find.text('Nothing skipped in this time.'), findsOneWidget);
    });

    testWidgets('fits a small phone', (tester) async {
      await show(tester, full, size: const Size(320, 480));
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('the play history is on by default and can be switched off', () async {
      final repo = SettingsRepository(db);
      expect((await repo.load()).playHistory, isTrue);
      await repo.setPlayHistory(false);
      expect((await repo.load()).playHistory, isFalse);
    });

    testWidgets('Clear play history asks first, then empties the log', (tester) async {
      final lib = LibraryRepository(db);
      await lib.recordPlayEvent(1, DateTime.now(), 60, 'finished');
      tester.view.physicalSize = const Size(500, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: SettingsScreen()),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField).first, 'play history');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('clear-play-history')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('forgets 1 recorded play'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(await tester.runAsync(lib.playEventCount), 0);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
