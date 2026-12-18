import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/karaoke/party_history.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart' show PartySong;
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/setlists/setlist_maker.dart';
import 'package:remote_tunes/features/setlists/setlist_sources.dart';
import 'package:remote_tunes/features/setlists/setlists_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show song;

List<SetlistSong> songs(int n, {String prefix = 'Song', bool karaoke = false}) => [
      for (var i = 0; i < n; i++)
        SetlistSong(
          key: karaoke ? '/k/$i.kar' : i,
          title: '$prefix $i',
          artist: 'Artist ${i % 12}',
          seconds: 200,
          energy: Energy.values[i % 3],
          plays: 1 + i % 5,
        ),
    ];

void main() {
  late List<List<int>> played;
  late List<(String, List<Object>)> saved;
  var libraryReads = 0;

  List<String>? partied;

  Future<void> open(WidgetTester tester, {List<SetlistSong>? library, List<SetlistSong>? karaoke, int seed = 1, bool? only, Future<List<SetlistSong>> Function(void Function(int, int) progress, bool Function() stopped)? all}) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: SetlistsScreen(
          karaoke: only,
          random: Random(seed),
          startParty: (paths) async => partied = paths,
          actions: SetlistActions(
            librarySongs: () async {
              libraryReads++;
              return library ?? songs(300);
            },
            karaokeSongs: () async => karaoke ?? songs(200, prefix: 'Kar', karaoke: true),
            karaokeAll: all,
            play: (ids) async => played.add(ids),
            savePlaylist: (name, ids) async {
              saved.add((name, ids));
              return 'Saved "$name".';
            },
            saveKaraokeList: (name, paths) async {
              saved.add((name, paths));
              return 'Saved the karaoke playlist "$name".';
            },
          ),
        ),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    played = [];
    saved = [];
    libraryReads = 0;
  });

  String title(WidgetTester tester, int row) => (tester.widget<ListTile>(find.byKey(Key('setlist-row-$row'))).title as Text).data!;

  testWidgets('Duets the first time: the progress card while every song is read, the screen kept on, Stop ends it', (tester) async {
    var stoppedAt = -1;
    var awake = 0;
    await open(tester, only: true, all: (progress, stopped) async {
      for (var i = 0; i <= 500; i += 50) {
        if (stopped()) {
          stoppedAt = i;
          break;
        }
        progress(i, 500);
        awake = ScreenAwake.holds;
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      return [for (final s in songs(40, prefix: 'Duo', karaoke: true)) s.marked(duet: true)];
    });
    await tester.tap(find.byKey(const Key('setlist-kind-duets')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(find.byKey(const Key('setlist-looking')), findsOneWidget);
    expect(find.text('Looking at the karaoke songs'), findsOneWidget);
    expect(awake, greaterThan(0), reason: 'the screen stays on');
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const Key('progress-stop')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(stoppedAt, greaterThan(0));
    expect(find.byKey(const Key('setlist-looking')), findsNothing, reason: 'the card closes');
    expect(ScreenAwake.holds, 0);
    expect(find.byKey(const Key('setlist-row-0')), findsOneWidget, reason: 'the list from the songs read');
  });

  testWidgets('Duets when every song was read before: no card', (tester) async {
    await open(tester, only: true, all: (progress, stopped) async {
      progress(500, 500);
      return [for (final s in songs(40, prefix: 'Duo', karaoke: true)) s.marked(duet: true)];
    });
    await tester.tap(find.byKey(const Key('setlist-kind-duets')));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byKey(const Key('setlist-looking')), findsNothing);
    expect(find.byKey(const Key('setlist-row-0')), findsOneWidget);
  });

  testWidgets("Karaoke's setlists are the karaoke ones (Party on each); Playlists' are the music ones (Play)", (tester) async {
    await open(tester, only: true);
    for (final k in SetlistKind.values) {
      expect(find.byKey(Key('setlist-kind-${k.name}')), k.karaoke ? findsOneWidget : findsNothing, reason: k.name);
    }
    await tester.tap(find.byKey(const Key('setlist-kind-slowSongs')));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('setlist-party')), findsOneWidget);
    expect(libraryReads, 0, reason: 'the music library is not read');
    await tester.pumpWidget(const SizedBox());
    await open(tester, only: false);
    expect(find.text('Make a list for me'), findsOneWidget);
    for (final k in SetlistKind.values) {
      expect(find.byKey(Key('setlist-kind-${k.name}')), k.karaoke ? findsNothing : findsOneWidget, reason: k.name);
    }
    expect(find.byKey(const Key('setlist-play')), findsOneWidget);
  });

  testWidgets('opens on a Karaoke Night with its length; it is saved as a karaoke playlist (no Play here)', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('setlist-summary')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('setlist-summary'))).data, matches(RegExp(r'^Karaoke Night · \d+ songs · \d+ min$')));
    expect(find.byKey(const Key('setlist-play')), findsNothing);
    expect(libraryReads, 0, reason: 'the library is read only when it is wanted');
    await tester.tap(find.byKey(const Key('setlist-save')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('setlist-name'))).controller!.text, startsWith('Karaoke Night '));
    await tester.enterText(find.byKey(const Key('setlist-name')), 'Friday');
    await tester.tap(find.byKey(const Key('setlist-name-ok')));
    await tester.pumpAndSettle();
    expect(saved.single.$1, 'Friday');
    expect(saved.single.$2.first, isA<String>());
    expect(find.text('Saved the karaoke playlist "Friday".'), findsOneWidget);
  });

  testWidgets('Party opens a party with the Karaoke Night in its order; the music lists have none', (tester) async {
    partied = null;
    await open(tester);
    final first = title(tester, 0);
    await tester.tap(find.byKey(const Key('setlist-party')));
    await tester.pump();
    expect(partied, isNotNull);
    expect(partied!.first, '/k/${first.split(' ').last}.kar');
    await tester.tap(find.byKey(const Key('setlist-kind-chill')));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('setlist-party')), findsNothing);
    expect(find.byKey(const Key('setlist-play')), findsOneWidget);
  });

  testWidgets('Warm Up plays from the library in the order shown; Regenerate makes another list', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('setlist-kind-warmUp')));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    final before = [for (var i = 0; i < 4; i++) title(tester, i)];
    await tester.tap(find.byKey(const Key('setlist-again')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect([for (var i = 0; i < 4; i++) title(tester, i)], isNot(before));
    final first = title(tester, 0);
    await tester.tap(find.byKey(const Key('setlist-play')));
    await tester.pumpAndSettle();
    expect(played.single, isNotEmpty);
    expect('Song ${played.single.first}', first);
  });

  testWidgets('a song swiped away can be put back; the list is kept for next time', (tester) async {
    await open(tester);
    final first = title(tester, 0), second = title(tester, 1);
    await tester.drag(find.byKey(const Key('setlist-row-0')), const Offset(-480, 0));
    await tester.pumpAndSettle();
    expect(title(tester, 0), second);
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(title(tester, 0), first);
    // Opened again (another chance): the same list, not a new one.
    await tester.pumpWidget(const SizedBox());
    await open(tester, seed: 99);
    expect(title(tester, 0), first);
    expect(title(tester, 1), second);
  });

  testWidgets('with nothing to choose from it says why, with a way to try again', (tester) async {
    await open(tester, karaoke: const []);
    expect(find.byKey(const Key('setlist-empty')), findsOneWidget);
    expect(find.textContaining('No karaoke songs yet'), findsOneWidget);
    expect(find.byKey(const Key('setlist-retry')), findsOneWidget);
    expect(find.byKey(const Key('setlist-save')), findsNothing);
  });

  group('where the songs come from', () {
    test('the library: its own songs with plays, skips and favourites, not the audiobooks, not the network ones', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = LibraryRepository(db);
      final rock = await repo.addSong(title: 'Loud', artist: 'A', album: 'x', filePath: '/m/loud.mp3', genre: 'Rock', durationSeconds: 200);
      final soft = await repo.addSong(title: 'Soft (Acoustic)', artist: 'B', album: 'x', filePath: '/m/soft.mp3');
      final book = await repo.addSong(title: 'Chapter 1', artist: 'C', album: 'Book', filePath: '/m/ch1.mp3');
      await repo.setAudiobook([book], true);
      await repo.setFavorite(soft, true);
      await repo.markPlayed(rock);
      final got = {for (final s in await librarySetlistSongs(db)) s.key: s};
      expect(got.keys, unorderedEquals([rock, soft]));
      expect(got[rock]!.energy, Energy.lively);
      expect(got[rock]!.plays, 1);
      expect(got[rock]!.lastPlayed, isNotNull);
      expect(got[rock]!.seconds, 200);
      expect(got[soft]!.energy, Energy.slow);
      expect(got[soft]!.favorite, isTrue);
    });

    test('karaoke: the songs sung before and those in playlists come first, with how fast each is from its file', () async {
      final all = [for (var i = 0; i < 30; i++) PartySong(number: i, title: 'K$i', artist: 'A$i', path: '/k/$i.kar')];
      final sung = [
        SungSong(at: DateTime(2026, 12, 1), path: '/k/3.kar', title: 'K3', artist: 'A3', singer: 'Ana', score: 92),
        SungSong(at: DateTime(2026, 12, 5), path: '/k/3.kar', title: 'K3', artist: 'A3', singer: 'Ben', score: 70),
        SungSong(at: DateTime(2026, 12, 2), path: '/gone.kar', title: 'Gone', artist: '', singer: 'Ana'),
      ];
      final bytes = song().bytes;
      final got = await karaokeSetlistSongs(
        songs: all,
        sung: sung,
        inPlaylists: ['/k/7.kar'],
        random: Random(1),
        most: 5,
        read: (p) async => p == '/k/9.kar' ? throw const FileSystemExceptionStub() : Uint8List.fromList(bytes),
      );
      final keys = got.map((s) => s.key).toList();
      expect(keys, containsAll(['/k/3.kar', '/k/7.kar']));
      expect(keys, isNot(contains('/gone.kar')));
      expect(got.length, lessThanOrEqualTo(5));
      final three = got.firstWhere((s) => s.key == '/k/3.kar');
      expect(three.plays, 2);
      expect(three.lastPlayed, DateTime(2026, 12, 5));
      expect(three.favorite, isTrue, reason: 'sung well once');
      expect(got.firstWhere((s) => s.key == '/k/7.kar').favorite, isTrue, reason: 'in a playlist');
      expect(three.seconds, greaterThan(0));
      expect(measureMidi(Uint8List.fromList(bytes))!.bpm, closeTo(120, 1), reason: 'the test song has no tempo of its own: 120');
    });
  });
}

class FileSystemExceptionStub implements Exception {
  const FileSystemExceptionStub();
}
