import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/repositories/settings_repository.dart';
import 'package:remote_tunes/providers/providers.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/insights/insights_data.dart';
import 'package:remote_tunes/features/insights/insights_screen.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late LibraryRepository repo;
  final now = DateTime(2026, 11, 25, 12);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = LibraryRepository(db);
  });
  tearDown(() => db.close());

  Future<int> add(String title, String artist, String album,
      {int seconds = 200, String? genre, int plays = 0, int skips = 0, DateTime? added, DateTime? last, bool fav = false}) async {
    final id = await repo.addSong(
        title: title, artist: artist, album: album, filePath: '/m/$title.mp3', durationSeconds: seconds);
    await db.customUpdate(
      'UPDATE songs SET genre = ?, play_count = ?, skip_count = ?, added_at = ?, last_played_at = ?, '
      'favorite = ?, file_size_bytes = 1000000 WHERE id = ?',
      variables: [
        Variable<String>(genre),
        Variable<int>(plays),
        Variable<int>(skips),
        Variable<DateTime>(added ?? now),
        Variable<DateTime>(last),
        Variable<bool>(fav),
        Variable<int>(id),
      ],
      updates: {db.songs},
    );
    return id;
  }

  test('an empty library has nothing to show', () async {
    expect((await loadInsights(db, now: now)).isEmpty, isTrue);
  });

  group('the numbers', () {
    setUp(() async {
      await add('One', 'Ann', 'Alpha', genre: 'Rock', plays: 5, skips: 1, last: now.subtract(const Duration(days: 1)), fav: true);
      await add('Two', 'Ann', 'Alpha', genre: 'rock', plays: 2, last: now.subtract(const Duration(days: 30)));
      await add('Three', 'Bob', 'Beta', genre: 'Jazz', skips: 4, added: DateTime(2026, 9, 10));
      await add('Four', 'Unknown artist', 'Unknown album');
    });

    test('totals: songs, time, size, artists, albums, favorites, never played, this week', () async {
      final d = await loadInsights(db, now: now);
      expect(d.songs, 4);
      expect(d.seconds, 800);
      expect(d.bytes, 4000000);
      expect(d.artists, 3);
      expect(d.albums, 3);
      expect(d.favorites, 1);
      expect(d.neverPlayed, 2);
      expect(d.playedThisWeek, 1);
    });

    test('genres are counted without minding capitals, biggest first', () async {
      final d = await loadInsights(db, now: now);
      expect(d.genres.map((g) => g.value), [2, 1]);
      expect(d.genres.last.label, 'Jazz');
    });

    test('top artists leave out unknown ones', () async {
      final d = await loadInsights(db, now: now);
      expect(d.topArtists.map((a) => a.label), ['Ann', 'Bob']);
      expect(d.topArtists.first.value, 2);
    });

    test('most played and most skipped carry the artist and the song', () async {
      final d = await loadInsights(db, now: now);
      expect(d.mostPlayed.first.label, 'One');
      expect(d.mostPlayed.first.value, 5);
      expect(d.mostPlayed.first.detail, 'Ann');
      expect(d.mostSkipped.first.label, 'Three');
      expect(d.mostSkipped.map((s) => s.label), ['Three', 'One']);
      expect(d.mostPlayed.first.ids, hasLength(1));
    });

    test('rows know their songs; never played and favorites leave audiobooks out', () async {
      final d = await loadInsights(db, now: now);
      expect(d.genres.first.ids, hasLength(2));
      expect(d.topArtists.first.ids, hasLength(2));
      expect(d.favoriteIds, hasLength(1));
      expect(d.neverPlayedIds, hasLength(2));
      await db.customStatement('INSERT INTO audiobooks (song_id) VALUES (${d.neverPlayedIds.first})');
      expect((await loadInsights(db, now: now)).neverPlayedIds, hasLength(1));
    });

    test('songs added: twelve months, the quiet ones as zero', () async {
      final d = await loadInsights(db, now: now);
      expect(d.addedByMonth, hasLength(12));
      expect(d.addedByMonth.first.label, '2025-12');
      expect(d.addedByMonth.last.label, '2026-11');
      expect(d.addedByMonth.last.value, 3);
      expect(d.addedByMonth.firstWhere((m) => m.label == '2026-09').value, 1);
      expect(d.addedByMonth.firstWhere((m) => m.label == '2026-03').value, 0);
    });
  });

  group('leaving things out', () {
    setUp(() async {
      await add('Rock One', 'Ann', 'Alpha', genre: 'Rock', plays: 3, skips: 1);
      await add('Sermon', 'Pastor', 'Sunday', genre: 'Christian', plays: 9, skips: 2);
      await add('Hymn', 'Choir', 'Praise', genre: 'gospel', plays: 4);
      final book = await add('Book One', 'Author', 'Novel', genre: 'Fiction', plays: 5);
      await db.customStatement('INSERT INTO audiobooks (song_id) VALUES ($book)');
      for (final id in [1, 2, 3, 4]) {
        await db.customStatement(
            "INSERT INTO play_events (song_id, started_at, heard_seconds, outcome) VALUES ($id, ${now.subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000}, 100, 'finished')");
      }
    });

    test('nothing is left out unless asked', () async {
      final d = await loadInsights(db, now: now);
      expect(d.songs, 4);
      expect({for (final g in d.genres) g.label.toLowerCase()}, {'rock', 'christian', 'gospel', 'fiction'});
    });

    test('Christian and Gospel songs, and audiobooks, are left out of the library numbers', () async {
      final d = await loadInsights(db, now: now, filter: const InsightsFilter(audiobooks: true, genres: {'christian', 'gospel'}));
      expect(d.songs, 1);
      expect(d.genres.map((g) => g.label), ['Rock']);
      expect(d.topArtists.map((a) => a.label), ['Ann']);
      expect(d.mostPlayed.map((s) => s.label), ['Rock One']);
      expect(d.seconds, 200);
      // The tag cleanup counts music only, and does not follow the genre list.
      expect(d.tags.songs, 3);
    });

    test('a genre can be left out without the audiobooks, and the other way round', () async {
      final onlyGenres = await loadInsights(db, now: now, filter: const InsightsFilter(genres: {'christian'}));
      expect(onlyGenres.genres.map((g) => g.label.toLowerCase()).toSet(), {'rock', 'gospel', 'fiction'});
      final onlyBooks = await loadInsights(db, now: now, filter: const InsightsFilter(audiobooks: true));
      expect(onlyBooks.genres.map((g) => g.label.toLowerCase()).toSet(), {'rock', 'christian', 'gospel'});
    });

    test('the listening numbers leave them out too', () async {
      final all = await loadListening(db, ListenPeriod.week, now: now);
      expect(all.plays, 4);
      final some = await loadListening(db, ListenPeriod.week,
          now: now, filter: const InsightsFilter(audiobooks: true, genres: {'christian', 'gospel'}));
      expect(some.plays, 1);
      expect(some.genres.map((g) => g.label), ['Rock']);
    });

    test('a genre with an apostrophe cannot break the question', () async {
      final d = await loadInsights(db, now: now, filter: const InsightsFilter(genres: {"rock 'n' roll"}));
      expect(d.songs, 4);
    });
  });

  group('the leave-out dialog', () {
    testWidgets('starts with Christian and Gospel and audiobooks, and what is chosen is kept', (tester) async {
      await repo.addSong(title: 'Rock One', artist: 'Ann', album: 'Alpha', filePath: '/m/r.mp3');
      await db.customUpdate("UPDATE songs SET genre = 'Christian'", updates: {db.songs});
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: InsightsScreen())));
      await tester.pump();
      final settings = SettingsRepository(db);
      await tester.tap(find.byKey(const Key('insights-leave-out')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('insights-genre-Christian')), findsOneWidget);
      expect(find.byKey(const ValueKey('insights-genre-Gospel')), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('insights-books'))).value, isTrue);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('insights-genre-Gospel')), matching: find.byTooltip('Delete')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('insights-genre-field')), 'Sermons');
      await tester.tap(find.byKey(const Key('insights-genre-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('insights-books')));
      await tester.pumpAndSettle();
      expect(await settings.readValue('insights.leaveGenres'), 'Christian|Sermons');
      expect(await settings.readValue('insights.leaveAudiobooks'), '0');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final filter = await container.read(insightsFilterProvider.future);
      expect(filter.audiobooks, isFalse);
      expect(filter.genres, {'christian', 'sermons'});
    });
  });

  group('tag cleanup in Insights', () {
    test('counts what is complete, updated, waiting and without a match', () async {
      final a = await add('A', 'Ann', 'Alpha');
      final b = await add('B', 'Unknown artist', 'Unknown album');
      final c = await add('C', 'Unknown artist', 'Unknown album');
      final d = await add('D', 'Unknown artist', 'Unknown album');
      final e = await add('E', 'Unknown artist', 'Unknown album');
      for (final (id, status) in [(b, 'new'), (c, 'nomatch'), (d, 'skipped'), (e, 'applied')]) {
        await db.customStatement("INSERT INTO tag_suggestions (song_id, status) VALUES ($id, '$status')");
      }
      await db.customStatement("INSERT INTO tag_changes (batch, song_id, old_json) VALUES (1, $e, '{}')");
      await db.customStatement("INSERT INTO tag_changes (batch, song_id, old_json) VALUES (1, $a, '{}')");
      final t = (await loadInsights(db, now: now)).tags;
      expect((t.songs, t.complete), (5, 1));
      expect((t.updated, t.needsReview, t.noMatch, t.setAside), (2, 1, 1, 1));
      expect(t.share, closeTo(0.2, 0.001));
      expect(t.untouched, isFalse);
    });

    test('an audiobook is not part of it', () async {
      final book = await add('Book', 'Unknown artist', 'Unknown album');
      await add('Song', 'Ann', 'Alpha');
      await db.customStatement('INSERT INTO audiobooks (song_id) VALUES ($book)');
      final t = (await loadInsights(db, now: now)).tags;
      expect((t.songs, t.complete, t.untouched), (1, 1, true));
    });
  });

  group('the library tab', () {
    final played = <(List<int>, int?)>[];

    Future<void> show(WidgetTester tester, LibraryInsights d, {Size size = const Size(500, 4000)}) async {
      played.clear();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: LibraryView(insights: d, onPlay: (ids, [start]) => played.add((ids, start)))),
      ));
      await tester.pumpAndSettle();
    }

    final full = LibraryInsights(
      songs: 128,
      seconds: 9 * 3600 + 7 * 60 + 26,
      bytes: 3 * 1024 * 1024 * 1024,
      artists: 10,
      albums: 20,
      favorites: 2,
      favoriteIds: const [7, 8],
      genres: const [
        InsightItem('Rock', 60, ids: [1, 2]),
        InsightItem('Jazz', 30, ids: [3]),
        InsightItem('Pop', 4),
        InsightItem('Folk', 3),
        InsightItem('Soul', 2),
        InsightItem('Blues', 1, ids: [4]),
      ],
      topArtists: const [InsightItem('Ann', 12, ids: [5, 6]), InsightItem('Bo', 6, ids: [9])],
      addedByMonth: [for (var i = 1; i <= 12; i++) InsightItem('2026-${i.toString().padLeft(2, '0')}', i == 3 ? 7 : 0)],
      mostPlayed: const [InsightItem('One', 5, detail: 'Ann', ids: [1]), InsightItem('Two', 4, ids: [2])],
    );

    testWidgets('shows how far the tag cleanup has come, or that it was never run', (tester) async {
      await show(tester, LibraryInsights(songs: 10, tags: const TagCleanupInsights(songs: 10, complete: 4)));
      expect(tester.widget<LinearProgressIndicator>(find.byKey(const Key('tag-progress'))).value, 0.4);
      expect(find.text('4 of 10 songs have an artist and an album (40%)'), findsOneWidget);
      expect(find.textContaining('Nothing searched or changed yet'), findsOneWidget);
      await show(
          tester,
          const LibraryInsights(
              songs: 10, tags: TagCleanupInsights(songs: 10, complete: 8, updated: 5, needsReview: 3, noMatch: 2, setAside: 1)));
      for (final (label, value) in [('Updated', '5'), ('Needs review', '3'), ('No match', '2')]) {
        expect(find.descendant(of: find.byKey(ValueKey('stat-$label')), matching: find.text(value)), findsOneWidget, reason: label);
      }
      expect(find.text('1 set aside for good.'), findsOneWidget);
      expect(find.textContaining('Nothing searched'), findsNothing);
      await show(tester, const LibraryInsights(songs: 3));
      expect(find.byKey(const Key('insights-tag-cleanup')), findsNothing, reason: 'no music to clean');
    });

    testWidgets('says so when there is nothing yet', (tester) async {
      await show(tester, const LibraryInsights());
      expect(find.textContaining('Nothing to show yet'), findsOneWidget);
    });

    testWidgets('shows the totals, the charts and the lists, with the small genres as Other', (tester) async {
      await show(tester, full);
      expect(find.text('128'), findsOneWidget);
      expect(find.text('9:07:26'), findsOneWidget);
      expect(find.text('3.0 GB'), findsOneWidget);
      expect(find.text('60 · 60%'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Blues'), findsNothing);
      expect(find.text('5 plays'), findsOneWidget);
      expect(find.text('Songs added, last 12 months'), findsOneWidget);
      expect(find.text('7 songs'), findsOneWidget);
      expect(find.byKey(const Key('chart-added')), findsOneWidget);
      expect(find.text('Nothing skipped yet.'), findsOneWidget);
      // The bar of the biggest is full; the other is half.
      expect(tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('bar-Top artists-Ann'))).value, 1.0);
      expect(tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('bar-Top artists-Bo'))).value, 0.5);
    });

    testWidgets('a song plays its list from there; groups ask first', (tester) async {
      await show(tester, full);
      await tester.tap(find.byKey(const ValueKey('song-Most played ever-Two')));
      expect(played.single.$1, [1, 2]);
      expect(played.single.$2, 2);
      played.clear();
      for (final (key, ids) in [
        ('ring-Rock', [1, 2]),
        ('ring-Other', [4]),
        ('row-Top artists-Ann', [5, 6]),
        ('stat-Favorites', [7, 8]),
      ]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        expect(played, isEmpty);
        await tester.tap(find.byKey(const Key('insight-play')));
        await tester.pumpAndSettle();
        expect(played.single.$1, ids, reason: key);
        played.clear();
      }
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
}
