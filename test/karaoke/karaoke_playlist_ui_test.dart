import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_library.dart';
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

    Future<void> openLibrary(WidgetTester tester, {bool startInParty = false, Size size = const Size(500, 1200), bool opened = false}) async {
      await shrink(tester, size: size);
      mine = Directory.systemTemp.createTempSync('mykarmid');
      addTearDown(() => mine.deleteSync(recursive: true));
      for (final name in ['Alpha Song', 'Bravo Song', 'Charlie Song']) {
        File('${mine.path}${Platform.pathSeparator}$name.kar').writeAsBytesSync(song().bytes);
      }
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: KaraokeLibraryScreen(
            engine: FakeKaraokeEngine(),
            store: SoundfontStore(folder: () async => throw UnimplementedError()),
            dataFolder: '${mine.path}${Platform.pathSeparator}no-data',
            customFolder: mine.path,
            startInParty: startInParty,
            openPath: opened ? '${mine.path}${Platform.pathSeparator}Alpha Song.kar' : null,
          ),
        ),
      ));
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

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
      for (final k in ['karaoke-party', 'karaoke-invite', 'karaoke-tv-screen', 'karaoke-sounds', 'karaoke-files', 'karaoke-rescan', 'karaoke-settings']) {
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
