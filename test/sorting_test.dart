import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/song_list_look.dart';
import 'package:remote_tunes/core/song_sort.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/music/queue_view.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue/queue_controller.dart';

import 'music_widgets_test.dart' show FakeMusicSource;

void main() {
  group('the library lists', () {
    late AppDatabase db;
    late LibraryRepository repo;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = LibraryRepository(db);
      for (final (title, artist, album, seconds, path) in [
        ('beta', 'Zed', 'One', 100, '/m/Bee/b.mp3'),
        ('Alpha', 'amy', 'Two', 300, '/m/ant/a.mp3'),
        ('gamma', '', 'Unknown album', 200, '/m/ant/g.mp3'),
      ]) {
        await repo.addSong(title: title, artist: artist, album: album, filePath: path, durationSeconds: seconds);
      }
    });
    tearDown(() => db.close());

    Future<List<String>> titles(SongSort? sort) async =>
        [for (final s in (await repo.songs(sort: sort?.name)).items) s.title];

    test('songs come in the order asked for, nothing to go by last', () async {
      expect(await titles(SongSort.title), ['Alpha', 'beta', 'gamma']);
      expect(await titles(SongSort.artist), ['Alpha', 'beta', 'gamma']);
      expect(await titles(SongSort.album), ['beta', 'Alpha', 'gamma']);
      expect(await titles(SongSort.longest), ['Alpha', 'gamma', 'beta']);
      expect(await titles(SongSort.newest), ['gamma', 'Alpha', 'beta']);
      expect(await titles(SongSort.oldest), ['beta', 'Alpha', 'gamma']);
      await repo.markPlayed((await repo.songs()).items.firstWhere((s) => s.title == 'beta').id);
      expect((await titles(SongSort.recent)).first, 'beta');
      expect(await titles(null), await titles(SongSort.usual));
      expect((await repo.songs(sort: 'rubbish; DROP TABLE songs')).total, 3);
    });

    test('pages keep the order', () async {
      final second = await repo.songs(sort: 'longest', offset: 1, limit: 1);
      expect(second.items.single.title, 'gamma');
    });

    test('folders by name either way, or by how many songs', () async {
      Future<List<String>> names(String? sort) async => [for (final f in (await repo.folders(sort: sort)).items) f.name];
      expect(await names(null), ['ant', 'Bee']);
      expect(await names('nameBack'), ['Bee', 'ant']);
      expect(await names('songs'), ['ant', 'Bee']);
    });
  });

  test('the order is remembered with the list\'s look, and old saved looks still read', () {
    final look = ListLook.standard.copyWith(sort: SongSort.longest.name);
    expect(look.isStandard, isFalse);
    expect(decodeListLooks(encodeListLooks({'songs': look}))['songs'], look);
    expect(ListLook.parse('list|1|0').sort, '');
    expect(ListLook.parse('list|0|0|x;y').sort, '');
  });

  group('sorting the queue', () {
    PlayableSong song(int id, String title, int seconds) =>
        PlayableSong(id: id, title: title, artist: 'A', album: 'B', filePath: '/$id.mp3', durationSeconds: seconds);

    test('rewrites the order, keeps the song playing, and play follows', () {
      final q = QueueController(random: Random(1))..replace([song(1, 'c', 1), song(2, 'a', 3), song(3, 'b', 2)]);
      q.sort((a, b) => a.song.title.compareTo(b.song.title));
      expect(q.entries.map((e) => e.song.title), ['a', 'b', 'c']);
      expect(q.current!.song.title, 'c');
      expect(q.currentIndex, 2);
      expect(q.back()!.song.title, 'b');
      expect(q.advance(auto: false)!.song.title, 'c');
    });

    test('with shuffle on, the shuffled play order is left alone', () {
      final q = QueueController(random: Random(3))
        ..replace([for (var i = 0; i < 6; i++) song(i, 'song ${6 - i}', i)])
        ..setShuffle(true);
      final next = q.peekNext()!.id;
      q.sort((a, b) => a.song.title.compareTo(b.song.title));
      expect(q.peekNext()!.id, next);
      expect(q.entries.first.song.title, 'song 1');
    });
  });

  group('the queue screen', () {
    Future<FakeMusicSource> open(WidgetTester tester, {required bool rewrites, double width = 400}) async {
      final source = FakeMusicSource(queue: [
        const RemoteQueueItem(queueItemId: 1, isCurrent: true, song: RemoteSong(id: 1, title: 'Zulu', artist: 'A', album: 'B', durationSeconds: 10)),
        const RemoteQueueItem(queueItemId: 2, isCurrent: false, song: RemoteSong(id: 2, title: 'Alpha', artist: 'A', album: 'B', durationSeconds: 20)),
      ]);
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: QueueView(
              source: source, revision: 1, currentIndex: 0, shuffle: false, repeat: RepeatMode.off, sortRewrites: rewrites),
        ),
      ));
      await tester.pumpAndSettle();
      return source;
    }

    Future<void> pick(WidgetTester tester, String label) async {
      await tester.tap(find.byKey(const Key('queue-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    double y(WidgetTester tester, String title) => tester.getTopLeft(find.text(title)).dy;

    testWidgets('set to rewrite, it asks the player to sort', (tester) async {
      final source = await open(tester, rewrites: true);
      await pick(tester, 'Title');
      expect(source.sorted, [SongSort.title]);
    });

    testWidgets('set to the view only, it reorders what is shown and leaves the queue', (tester) async {
      final source = await open(tester, rewrites: false);
      expect(y(tester, 'Zulu'), lessThan(y(tester, 'Alpha')));
      await pick(tester, 'Title');
      expect(source.sorted, isEmpty);
      expect(y(tester, 'Alpha'), lessThan(y(tester, 'Zulu')));
      expect(find.textContaining('play order is unchanged'), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
      await pick(tester, 'Play order');
      expect(y(tester, 'Zulu'), lessThan(y(tester, 'Alpha')));
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(2));
    });

    testWidgets('the row of buttons fits a narrow phone', (tester) async {
      await open(tester, rewrites: true, width: 320);
      expect(tester.takeException(), isNull);
    });
  });
}
