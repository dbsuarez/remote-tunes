import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/setlists/song_traits.dart' show SongMarks;
import 'package:remote_tunes/features/karaoke/song_pack.dart' show buildSongPack;
import 'package:remote_tunes/features/karaoke/karaoke_library.dart';
import 'package:remote_tunes/features/karaoke/last_queue.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlist_ui.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  late KaraokePlaylists lists;
  var n = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({'karaoke_folder': '/songs'});
    n = 0;
    lists = KaraokePlaylists(newId: () => 'p${++n}');
  });

  Future<void> shrink(WidgetTester tester, {Size size = const Size(500, 1200)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  group('a playlist page', () {
    late List<(List<String>, int)> played;

    Future<void> open(WidgetTester tester, {String id = 'p1'}) async {
      await shrink(tester);
      played = [];
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlaylistScreen(lists: lists, id: id, nameOf: (p) => p.split('/').last, onPlay: (q, i) => played.add((q, i)), random: math.Random(3)),
      ));
      await tester.pump();
    }

    testWidgets('lists the songs in order; a tap plays from that song, Play from the first, Shuffle in another order', (tester) async {
      await lists.create('Mix', ['/a.kar', '/b.kar', '/c.kar']);
      await open(tester);
      expect(find.text('a.kar'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kpl-song-/b.kar')));
      expect(played.last.$1, ['/a.kar', '/b.kar', '/c.kar']);
      expect(played.last.$2, 1);
      await tester.tap(find.byKey(const Key('kpl-play')));
      expect(played.last.$2, 0);
      await tester.tap(find.byKey(const Key('kpl-shuffle')));
      expect(played.last.$1.toSet(), {'/a.kar', '/b.kar', '/c.kar'});
      expect(played.last.$1.length, 3);
      await done(tester);
    });

    testWidgets('songs are taken out, and dragged into another order', (tester) async {
      await lists.create('Mix', ['/a.kar', '/b.kar', '/c.kar']);
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('kpl-remove-/b.kar')));
      await tester.pump();
      expect(lists.byId('p1')!.songs, ['/a.kar', '/c.kar']);
      final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('kpl-drag-/a.kar'))));
      await tester.pump(const Duration(milliseconds: 200));
      for (var i = 0; i < 8; i++) {
        await g.moveBy(const Offset(0, 14));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(lists.byId('p1')!.songs, ['/c.kar', '/a.kar']);
      await done(tester);
    });

    testWidgets('rename, and delete after asking', (tester) async {
      await lists.create('Mix', ['/a.kar']);
      await open(tester);
      await tester.tap(find.byKey(const Key('kpl-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('kpl-name')), 'Friday');
      await tester.tap(find.byKey(const Key('kpl-name-ok')));
      await tester.pumpAndSettle();
      expect(lists.byId('p1')!.name, 'Friday');
      await tester.tap(find.byKey(const Key('kpl-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Friday"?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lists.lists, hasLength(1));
      await tester.tap(find.byKey(const Key('kpl-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('kpl-delete-yes')));
      await tester.pumpAndSettle();
      expect(lists.lists, isEmpty);
      await done(tester);
    });

    testWidgets('an empty playlist says how to fill it', (tester) async {
      await lists.create('Empty');
      await open(tester);
      expect(find.byKey(const Key('kpl-empty')), findsOneWidget);
      await done(tester);
    });
  });

  group('the song list', () {
    // Three songs in a MyKarMid folder: they are numbered 1 to 3 (by name) when the screen opens.
    late Directory mine;
    String songPath(int n, String name) => '${mine.path}${Platform.pathSeparator}${n.toString().padLeft(6, '0')} - $name.kar';

    Future<void> openLibrary(WidgetTester tester, {bool startInParty = false, bool alwaysParty = false, VoidCallback? afterParty, List<String> Function()? startQueue, Size size = const Size(500, 1200), bool opened = false, void Function()? before, String? dataFolder, bool empty = false, Future<bool> Function(BuildContext context)? getNearby}) async {
      await shrink(tester, size: size);
      mine = Directory.systemTemp.createTempSync('mykarmid');
      addTearDown(() => mine.deleteSync(recursive: true));
      for (final name in empty ? const <String>[] : ['Alpha Song', 'Bravo Song', 'Charlie Song']) {
        File('${mine.path}${Platform.pathSeparator}$name.kar').writeAsBytesSync(song().bytes);
      }
      before?.call();
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: KaraokeLibraryScreen(
            engine: FakeKaraokeEngine(),
            store: SoundfontStore(folder: () async => throw UnimplementedError()),
            dataFolder: dataFolder ?? '${mine.path}${Platform.pathSeparator}no-data',
            customFolder: mine.path,
            startInParty: startInParty,
            alwaysParty: alwaysParty,
            afterParty: afterParty,
            startQueue: startQueue?.call() ?? const [],
            openPath: opened ? '${mine.path}${Platform.pathSeparator}Alpha Song.kar' : null,
            getNearby: getNearby,
          ),
        ),
      ));
      // At least a second, and on while the songs are still being read (the kept names and order are files read and written too).
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
        if (i >= 24 && find.byType(LinearProgressIndicator).evaluate().isEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
    }

    testWidgets('no songs yet: the first button gets them from a phone nearby; songs that came are read at once', (tester) async {
      var asked = 0;
      await openLibrary(tester, empty: true, getNearby: (context) async {
        asked++;
        File('${mine.path}${Platform.pathSeparator}Delta Song.kar').writeAsBytesSync(song().bytes);
        return true;
      });
      expect(find.textContaining('Get them from a phone nearby'), findsOneWidget);
      await tester.tap(find.byKey(const Key('karaoke-get-nearby')));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(asked, 1);
      expect(find.text('Delta Song'), findsOneWidget);
    });

    testWidgets("a pack song is copied out to MyKarMid/Edited to be changed, and the pack's version comes back", (tester) async {
      final packDir = (await tester.runAsync(() async {
        final d = Directory.systemTemp.createTempSync('pack');
        final src = Directory('${d.path}/src')..createSync();
        File('${src.path}/000145 - Hark - Christmas Song.kar').writeAsBytesSync(song().bytes);
        await buildSongPack(src, Directory('${d.path}/data'));
        return d;
      }))!;
      addTearDown(() => packDir.deleteSync(recursive: true));
      await openLibrary(tester, dataFolder: '${packDir.path}/data');
      Future<void> wait() async {
        for (var i = 0; i < 25; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pumpAndSettle();
        }
      }

      await wait();
      final copy = File('${mine.path}${Platform.pathSeparator}Edited${Platform.pathSeparator}000145 - Hark - Christmas Song.kar');
      await tester.tap(find.byKey(const ValueKey('karaoke-menu-pack:000145')));
      await tester.pumpAndSettle();
      expect(find.text("Use the pack's version"), findsNothing);
      await tester.tap(find.text('Copy out to edit'));
      await wait();
      expect(copy.existsSync(), isTrue);
      expect(find.textContaining('· Edited'), findsOneWidget);
      expect(find.byKey(ValueKey('karaoke-song-${songPath(146, 'Alpha Song')}')), findsOneWidget, reason: 'my songs are numbered after the pack, as before');

      await tester.tap(find.byKey(const ValueKey('karaoke-menu-pack:000145')));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Use the pack's version"));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('karaoke-use-pack')));
      await wait();
      expect(copy.existsSync(), isFalse);
      expect(find.textContaining('· Edited'), findsNothing);
      await done(tester);
    });

    testWidgets('a song opened from another app plays at once', (tester) async {
      await openLibrary(tester, opened: true);
      expect(find.byType(KaraokePlayerScreen), findsOneWidget);
      await done(tester);
    });

    testWidgets('the search box has a clear button once something is typed', (tester) async {
      await openLibrary(tester);
      expect(find.byKey(const Key('karaoke-search-clear')), findsNothing);
      await tester.enterText(find.byKey(const Key('karaoke-search')), 'bravo');
      await tester.pump();
      expect(find.byKey(ValueKey('karaoke-song-${songPath(1, 'Alpha Song')}')), findsNothing);
      await tester.tap(find.byKey(const Key('karaoke-search-clear')));
      await tester.pump();
      expect(find.byKey(const Key('karaoke-search-clear')), findsNothing);
      expect(find.byKey(ValueKey('karaoke-song-${songPath(1, 'Alpha Song')}')), findsOneWidget);
      await done(tester);
    });

    testWidgets('a song put in Duets (or Birit) from its menu is kept so', (tester) async {
      await openLibrary(tester);
      final path = songPath(1, 'Alpha Song');
      for (final (item, birit) in [('Put in Duets', false), ('Put in Birit', true)]) {
        await tester.tap(find.byKey(ValueKey('karaoke-menu-$path')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        final marks = await tester.runAsync(SongMarks.load);
        expect(birit ? marks!.birit(path) : marks!.duet(path), isTrue, reason: item);
      }
      await done(tester);
    });

    testWidgets("Karaoke's menu has the Setlists (they left the side menu)", (tester) async {
      await openLibrary(tester);
      await tester.tap(find.byKey(const Key('karaoke-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-setlists')), findsOneWidget);
      expect(find.text('Setlists'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await done(tester);
    });

    testWidgets('a song goes into a new playlist, then another into it; the Playlists tab shows it and opens its page', (tester) async {
      await openLibrary(tester);
      expect(find.byKey(ValueKey('karaoke-song-${songPath(1, 'Alpha Song')}')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('karaoke-menu-${songPath(1, 'Alpha Song')}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to a playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('kpl-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('kpl-name')), 'Party');
      await tester.tap(find.byKey(const Key('kpl-name-ok')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Made "Party"'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('karaoke-menu-${songPath(3, 'Charlie Song')}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to a playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(SimpleDialog), matching: find.text('Party')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      // The Playlists tab.
      await tester.tap(find.descendant(of: find.byKey(const Key('karaoke-tabs')), matching: find.text('Playlists')));
      await tester.pumpAndSettle();
      expect(find.text('Party'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      await tester.tap(find.text('Party'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha_Song.kar'), findsNothing, reason: 'named like the song list names them');
      expect(find.text('Alpha Song'), findsOneWidget);
      expect(find.text('Charlie Song'), findsOneWidget);
      await done(tester);
    });

    testWidgets('the app bar has one menu with everything but the songs; the party and Settings are in it', (tester) async {
      await openLibrary(tester);
      expect(find.byKey(const Key('karaoke-menu')), findsOneWidget);
      expect(find.byIcon(Icons.celebration_rounded), findsNothing, reason: 'no loose icons in the bar');
      expect(find.byIcon(Icons.piano_rounded), findsNothing);
      await tester.tap(find.byKey(const Key('karaoke-menu')));
      await tester.pumpAndSettle();
      for (final k in ['karaoke-party', 'karaoke-invite', 'karaoke-tv-screen', 'karaoke-sounds', 'karaoke-files', 'karaoke-share', 'karaoke-get', 'karaoke-rescan', 'karaoke-settings']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await tester.tap(find.byKey(const Key('karaoke-settings')));
      await tester.pumpAndSettle();
      expect(find.text('SETTINGS'), findsOneWidget);
      expect(find.byKey(const Key('ks-start-party')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('st-sound')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('st-sound')));
      await tester.pump();
      expect(find.byKey(const Key('ks-sounds')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ps-close')));
      await tester.pumpAndSettle();
      await done(tester);
    });

    testWidgets('Start on Party Mode (on unless turned off) opens the party screen by itself, once', (tester) async {
      SharedPreferences.setMockInitialValues({});
      // The party screen is for a phone held sideways.
      await openLibrary(tester, startInParty: true, size: const Size(1000, 500));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byKey(const Key('party-select')), findsOneWidget);
      // Leaving the party lands on the list of songs, which stays.
      await tester.tap(find.byKey(const Key('party-host-button')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('hp-end')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('end-yes')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byKey(const Key('karaoke-list')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the Party icon opens the party even with Start on Party Mode off, and says when it ends', (tester) async {
      SharedPreferences.setMockInitialValues({'karaoke_start_party': false});
      var ended = 0;
      await openLibrary(tester, startInParty: true, alwaysParty: true, afterParty: () => ended++, size: const Size(1000, 500));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byKey(const Key('party-select')), findsOneWidget);
      expect(PartyStageScreen.showing, 1);
      expect(ended, 0);
      await tester.tap(find.byKey(const Key('party-host-button')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('hp-end')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('end-yes')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(ended, 1);
      expect(PartyStageScreen.showing, 0);
      await done(tester);
    });

    testWidgets('a Karaoke Night opens the party with its songs waiting (those still here), and none starts by itself', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await openLibrary(tester, startInParty: true, alwaysParty: true, size: const Size(1000, 500),
          startQueue: () => [songPath(3, 'Charlie Song'), '${mine.path}${Platform.pathSeparator}gone.kar', songPath(1, 'Alpha Song')]);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.tap(find.byKey(const Key('party-host-button')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('hp-queue-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('hp-queue-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('hp-queue-2')), findsNothing, reason: 'the gone song is left out');
      expect(find.descendant(of: find.byKey(const ValueKey('hp-queue-0')), matching: find.textContaining('Charlie')), findsOneWidget);
      await done(tester);
    });

    testWidgets('the Party icon covers the list of songs while they are read; with no songs the list shows after all', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await openLibrary(tester, startInParty: true, alwaysParty: true, size: const Size(1000, 500), before: () {
        for (final f in mine.listSync()) {
          f.deleteSync();
        }
      });
      expect(find.byKey(const Key('party-opening')), findsNothing);
      expect(find.byKey(const Key('party-select')), findsNothing);
      expect(find.byType(KaraokeLibraryScreen), findsOneWidget);
      expect(find.text('Karaoke'), findsWidgets, reason: 'the screen of songs, with what it has to say');
      await done(tester);
    });

    testWidgets('while the songs are read, the Party icon shows only the cover', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await shrink(tester, size: const Size(1000, 500));
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: KaraokeLibraryScreen(
            engine: FakeKaraokeEngine(),
            store: SoundfontStore(folder: () async => throw UnimplementedError()),
            dataFolder: '/no-data',
            customFolder: '/no-songs',
            startInParty: true,
            alwaysParty: true,
          ),
        ),
      ));
      expect(find.byKey(const Key('party-opening')), findsOneWidget);
      expect(find.byKey(const Key('karaoke-list')), findsNothing);
      await done(tester);
    });

    group('the last queue', () {
      // A queue kept by a party that closed by itself: Bravo (asked for by Ana), Charlie, and a song that is gone.
      void kept({String? mode, Duration ago = const Duration(minutes: 20)}) => SharedPreferences.setMockInitialValues({
            if (mode != null) 'party_lastQueue': mode,
            LastQueue.key: jsonEncode({
              'at': DateTime.now().subtract(ago).millisecondsSinceEpoch,
              'songs': [
                {'p': songPath(2, 'Bravo Song'), 'by': 'Ana'},
                {'p': songPath(3, 'Charlie Song')},
                {'p': '${mine.path}${Platform.pathSeparator}gone.kar'},
              ],
            }),
          });

      Future<void> party(WidgetTester tester, {String? mode, Duration ago = const Duration(minutes: 20)}) async {
        await openLibrary(tester, startInParty: true, size: const Size(1000, 500), before: () => kept(mode: mode, ago: ago));
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 150));
        }
      }

      Future<List<String>> waiting(WidgetTester tester) async {
        await tester.tap(find.byKey(const Key('party-host-button')));
        await tester.pump(const Duration(milliseconds: 400));
        return [for (var i = 0; find.byKey(ValueKey('hp-queue-$i')).evaluate().isNotEmpty; i++) i.toString()];
      }

      Future<void> stop(WidgetTester tester) async {
        // The party is ended (the song stops, the queue is cleared), as the host would.
        if (find.byKey(const Key('hp-end')).evaluate().isEmpty) {
          await tester.tap(find.byKey(const Key('party-host-button')));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.tap(find.byKey(const Key('hp-end')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const Key('end-yes')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect((await SharedPreferences.getInstance()).getString(LastQueue.key), isNull, reason: 'ended: nothing to bring back');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 4));
        // The song that started is let go of before its folder is taken away.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      }

      testWidgets('asked: BRING BACK puts the songs that are still there back, with who asked, and they wait for Start the queue', (tester) async {
        await party(tester);
        expect(find.byKey(const Key('lq-dialog')), findsOneWidget);
        expect(find.textContaining('2 songs were waiting'), findsOneWidget, reason: 'the song that is gone does not count');
        await tester.tap(find.byKey(const Key('lq-back')));
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 150));
        }
        // It waits for the host (the TV may need linking first): nothing starts by itself.
        expect(find.byKey(const Key('party-select')), findsOneWidget);
        expect(find.byKey(const Key('party-start-queue')), findsOneWidget);
        expect(find.textContaining('2 waiting'), findsOneWidget);
        // Start the queue: Bravo is sung, Charlie waits.
        await tester.tap(find.byKey(const Key('party-start-queue')));
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect(find.byKey(const Key('party-start-queue')), findsNothing);
        expect(await waiting(tester), hasLength(1));
        expect(find.descendant(of: find.byKey(const ValueKey('hp-queue-0')), matching: find.textContaining('Charlie Song')), findsOneWidget);
        await stop(tester);
      });

      testWidgets('asked: START FRESH starts with an empty queue, and the kept one is let go', (tester) async {
        await party(tester);
        await tester.tap(find.byKey(const Key('lq-fresh')));
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect(await waiting(tester), isEmpty);
        expect((await SharedPreferences.getInstance()).getString(LastQueue.key), isNull);
        await stop(tester);
      });

      testWidgets('"Always bring back": no question, the songs are back', (tester) async {
        await party(tester, mode: 'always');
        expect(find.byKey(const Key('lq-dialog')), findsNothing);
        expect(find.byKey(const Key('party-start-queue')), findsOneWidget);
        expect(await waiting(tester), hasLength(2), reason: 'it waits for Start the queue');
        await stop(tester);
      });

      testWidgets('"Never": no question and an empty queue', (tester) async {
        await party(tester, mode: 'never');
        expect(find.byKey(const Key('lq-dialog')), findsNothing);
        expect(await waiting(tester), isEmpty);
        await stop(tester);
      });

      testWidgets('a queue more than a day old is from another party: no question', (tester) async {
        await party(tester, ago: const Duration(days: 2));
        expect(find.byKey(const Key('lq-dialog')), findsNothing);
        expect(await waiting(tester), isEmpty);
        await stop(tester);
      });
    });

    testWidgets('with Start on Party Mode off the list of songs stays', (tester) async {
      SharedPreferences.setMockInitialValues({'karaoke_start_party': false});
      await openLibrary(tester, startInParty: true);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byKey(const Key('party-select')), findsNothing);
      expect(find.byKey(const Key('karaoke-list')), findsOneWidget);
      await done(tester);
    });

    testWidgets('a new playlist can be made empty from the Playlists tab', (tester) async {
      await openLibrary(tester);
      await tester.tap(find.descendant(of: find.byKey(const Key('karaoke-tabs')), matching: find.text('Playlists')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-no-playlists')), findsOneWidget);
      await tester.tap(find.byKey(const Key('karaoke-new-playlist')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('kpl-name')), 'Later');
      await tester.tap(find.byKey(const Key('kpl-name-ok')));
      await tester.pumpAndSettle();
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('0 songs'), findsOneWidget);
      await done(tester);
    });
  });

  group('playing a playlist', () {
    Future<void> open(WidgetTester tester, FakeKaraokeEngine engine, {List<String> queue = const [], String path = '/s/one.kar'}) async {
      await shrink(tester);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: path,
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: song().bytes,
          queue: queue,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('one song alone has the previous and next buttons, but they do nothing', (tester) async {
      await open(tester, FakeKaraokeEngine());
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-next-song'))).onPressed, isNull);
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-prev-song'))).onPressed, isNull);
      await done(tester);
    });

    testWidgets('with a playlist: the first has no previous, and next goes to the next song', (tester) async {
      final engine = FakeKaraokeEngine();
      await open(tester, engine, queue: ['/s/one.kar', '/s/two.kar', '/s/three.kar']);
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-prev-song'))).onPressed, isNull);
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-next-song'))).onPressed, isNotNull);
      engine.calls.clear();
      await tester.tap(find.byKey(const Key('karaoke-next-song')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.calls, contains('stop'), reason: 'the first song was stopped for the next');
      await done(tester);
    });

    testWidgets('a song that ends is followed by the next one of the playlist after a moment', (tester) async {
      final engine = FakeKaraokeEngine();
      await open(tester, engine, queue: ['/s/one.kar', '/s/two.kar']);
      engine
        ..done = true
        ..playing = false
        ..tick = 4000;
      await tester.pump(const Duration(milliseconds: 100)); // the player is asked where it is
      engine.calls.clear();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 1800));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.calls, contains('stop'));
      await done(tester);
    });
  });
}
