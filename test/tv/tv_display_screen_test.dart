import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart' show PartyStroked;
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

class _Room extends FileAccess {
  const _Room();
  @override
  Future<({int free, int total})?> space([String path = '']) async => (free: 5200000000, total: 8000000000);
}

void main() {
  late FakeKaraokeEngine engine;
  late TvDisplayServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = FakeKaraokeEngine();
    server = TvDisplayServer(engine: engine, store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'Living room', newPin: () => '4821');
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(server: server, exitable: false)));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  void withSong() {
    final f = song();
    server.display
      ..file = f
      ..phone = 'Dan phone'
      ..playing = true;
    server.display.changed();
  }

  testWidgets('before a phone comes: the name of the TV, what to do and the four digits', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    expect(find.text('4821'), findsOneWidget);
    expect(find.text('Living room'), findsOneWidget);
    expect(find.byKey(const Key('tv-bar')), findsNothing);
    await close(tester);
  });

  testWidgets('the start page says how much room the TV has, for copying songs to it', (tester) async {
    expect(find.byKey(const Key('tv-room')), findsNothing);
    server = TvDisplayServer(engine: engine, store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'Living room', newPin: () => '4821', files: const _Room());
    await open(tester);
    await tester.pump();
    expect(find.text('Free space on this TV: 5.2 GB of 8.0 GB'), findsOneWidget);
    await close(tester);
  });

  Future<Completer<String?>> openAuto(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = Completer<String?>();
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(server: server, exitable: false, autoParty: true, startParty: (_, {restore = false}) => started.future)));
    await tester.pump();
    await tester.pump();
    return started;
  }

  testWidgets('opening straight into the party: a loading screen, like a karaoke machine booting, until the songs and the sounds are ready', (tester) async {
    final hold = engine.holdPrepare = Completer<void>();
    final started = await openAuto(tester);
    expect(find.byKey(const Key('tv-boot')), findsOneWidget);
    expect(find.byKey(const Key('tv-boot-songs')), findsOneWidget);
    // Back does nothing while it loads.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-boot')), findsOneWidget);
    started.complete(null);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byKey(const Key('tv-boot')), findsOneWidget, reason: 'the party waits for the sounds');
    expect(find.byKey(const Key('tv-boot-sounds')), findsOneWidget);
    hold.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byKey(const Key('tv-boot')), findsNothing);
    expect(engine.calls, contains('prepare bundled'));
    await close(tester);
  });

  testWidgets('no songs on the TV: the loading screen goes and the start page shows as it was', (tester) async {
    final started = await openAuto(tester);
    expect(find.byKey(const Key('tv-boot')), findsOneWidget);
    started.complete('No songs on this TV yet. Get songs from the internet (below), or copy them from a phone.');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('tv-boot')), findsNothing);
    expect(find.byKey(const Key('tv-start-party')), findsOneWidget);
    expect(engine.calls, isEmpty, reason: 'no sounds loaded for nothing');
    await close(tester);
  });

  testWidgets('the start page: Get songs from the internet, and what is new online when the TV started', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ({int files, int bytes})? news = (files: 12, bytes: 40000000);
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: TvDisplayScreen(
        server: server,
        exitable: false,
        startParty: (_, {restore = false}) async => 'No songs on this TV yet.',
        onlineNews: () async => news,
        getSongs: (_) async {
          opened++;
          news = null;
          return true;
        },
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.textContaining('New songs are online: 12 files, 40 MB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tv-get-songs')));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(opened, 1);
    expect(find.textContaining('New songs are online'), findsNothing, reason: 'looked again after they came');
    expect(find.byKey(const Key('tv-get-songs')), findsOneWidget);
    await close(tester);
  });

  testWidgets('a TV box with its transition animations off (a Mi Box comes so) still counts the score up and throws the confetti', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(server: server, exitable: false)));
    await tester.pump();
    withSong();
    server.display.party = {'kind': 'score', 'singer': 'Ana', 'title': 'Waterloo', 'score': 80, 'votes': 0};
    server.display.changed();
    var rained = false;
    for (var i = 0; i < 60 && !rained; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      rained = find.byKey(const Key('party-confetti')).evaluate().isNotEmpty;
    }
    expect(rained, isTrue);
    await close(tester);
  });

  testWidgets('a change of the melody shows a moment on the TV: its percent and a bar', (tester) async {
    await open(tester);
    withSong();
    server.display.melody = 50;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-melody-osd')), findsNothing, reason: 'a song coming with its melody is not a change');
    server.display.melody = 75;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-melody-osd')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('tv-melody-osd')), matching: find.text('Melody 75%')), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.descendant(of: find.byKey(const Key('tv-melody-osd')), matching: find.byType(LinearProgressIndicator))).value, 0.75);
    server.display.melody = 0;
    server.display.changed();
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('tv-melody-osd')), matching: find.text('Melody off')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('tv-melody-osd')), findsNothing, reason: 'it goes by itself');
    await close(tester);
  });

  testWidgets('a note shows in the top right while a song plays with its melody on; none when it is off or nothing plays', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('melody-on-badge')), findsNothing, reason: 'nothing plays');
    withSong();
    server.display.melody = 50;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('melody-on-badge')), findsOneWidget);
    server.display.melody = 0;
    server.display.changed();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // it fades out
    expect(find.byKey(const Key('melody-on-badge')), findsNothing, reason: 'off');
    await close(tester);
  });

  testWidgets('the TV shows how many songs wait as the phone does: the outlined R and the number, before the next song', (tester) async {
    await open(tester);
    withSong();
    await tester.pump();
    expect(find.byKey(const Key('party-reserved-mark')), findsNothing, reason: 'nothing waits');
    server.display.kNext = ['012345  –  Waterloo  (Ana)', '000021  –  Dancing Queen  (Ben)'];
    server.display.changed();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('party-reserved-mark')), findsOneWidget);
    expect(tester.widget<PartyStroked>(find.byKey(const Key('party-reserved-count'))).text, '2');
    expect(tester.getTopLeft(find.byKey(const Key('party-reserved-mark'))).dx, lessThan(tester.getTopLeft(find.byKey(const Key('tv-song-next'))).dx));
    await close(tester);
  });

  testWidgets('a change of the key or speed mid-song shows a moment on the TV; a song starting in its remembered key does not', (tester) async {
    await open(tester);
    withSong();
    server.display.key = 2; // remembered, set as the song comes
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-tune-osd')), findsNothing, reason: 'the song just came');
    await tester.pump(const Duration(seconds: 4));
    server.display.key = 3;
    server.display.changed();
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('tv-tune-osd')), matching: find.text('Key +3')), findsOneWidget);
    server.display.tempo = 0.95;
    server.display.changed();
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('tv-tune-osd')), matching: find.text('Speed 95%')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('tv-tune-osd')), findsNothing, reason: 'it goes by itself');
    await close(tester);
  });

  testWidgets('while the sounds are got ready the TV says so at the bottom (the countdown would seem stuck)', (tester) async {
    await open(tester);
    withSong();
    server.display.loadingSounds = true;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-loading-sounds')), findsOneWidget);
    expect(find.textContaining('Loading the sounds'), findsOneWidget);
    server.display.loadingSounds = false;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-loading-sounds')), findsNothing);
    await close(tester);
  });

  testWidgets('with a song: the words, and the bar is hidden until a key of the remote is pressed', (tester) async {
    await open(tester);
    withSong();
    await tester.pump();
    expect(find.byKey(const Key('tv-waiting')), findsNothing);
    expect(find.byKey(const Key('stage-current')), findsWidgets);
    expect(tester.getTopLeft(find.byKey(const Key('tv-bar'))).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const Key('tv-fit'))).dy), reason: 'out of sight (below the picture, which is clipped)');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('tv-bar'))).dy, lessThan(1080));
    // The arrows move along the bar and OK presses the one that is on.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(engine.calls, contains('pause'), reason: 'it was playing');
    await tester.pump(const Duration(seconds: 7));
    await close(tester);
  });

  testWidgets('the media keys work with the bar hidden: play/pause, and the fast keys move 10 seconds', (tester) async {
    await open(tester);
    withSong();
    await tester.pump();
    server.display.tick = 2400;
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();
    expect(engine.calls, contains('pause'));
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
    await tester.pump();
    expect(engine.tick, 4800, reason: '10 seconds on is past the end of this short song, so the end');
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    await tester.pump();
    expect(engine.tick, 0, reason: '10 seconds back is before the start');
    await close(tester);
  });

  testWidgets('music cast from the phone: the song and the artist large, the time, and the player buttons always there', (tester) async {
    await open(tester);
    server.display
      ..cast = const TvCast(title: 'Killing in the Name', artist: 'Rage', durationMs: 200000)
      ..phone = 'Dan phone'
      ..playing = true;
    server.display.position.value = 65000;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-cast')), findsOneWidget);
    expect(find.text('Killing in the Name'), findsOneWidget);
    expect(find.text('Rage'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('-2:15'), findsOneWidget);
    expect(find.byKey(const Key('tv-next')), findsOneWidget, reason: 'no key press is needed to see the buttons');
    expect(find.byKey(const Key('tv-slower')), findsNothing, reason: 'speed and key are karaoke only');
    expect(find.byKey(const Key('tv-key-up')), findsNothing);
    await close(tester);
  });

  testWidgets('music cast with words: the cover and the song on the left, the words very large on the right', (tester) async {
    await open(tester);
    server.display
      ..cast = const TvCast(title: 'Killing in the Name', artist: 'Rage', durationMs: 200000)
      ..castLines = const [(1000, 'First words'), (5000, 'Second words')]
      ..phone = 'Dan phone'
      ..playing = true;
    server.display.position.value = 1500;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-cast-words')), findsNothing, reason: 'the words come with the Lyrics pill');
    await tester.tap(find.byKey(const Key('tv-pill-words')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-cast-words')), findsOneWidget);
    expect(find.text('Killing in the Name'), findsOneWidget);
    expect(find.text('First words', findRichText: true), findsWidgets);
    await close(tester);
  });

  testWidgets('a phone used as the TV can be left: the Back button and the system back both return to the page before', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: Text('the list')),
    ));
    Future<void> openIt() async {
      unawaited(key.currentState!.push(MaterialPageRoute<void>(builder: (_) => TvDisplayScreen(server: server))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    }

    await openIt();
    await tester.tap(find.byKey(const Key('tv-leave')));
    await tester.pumpAndSettle();
    expect(find.text('the list'), findsOneWidget);
    await openIt();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('the list'), findsOneWidget);
  });

  testWidgets('Back hides the bar first; then it sends the phone away and shows the waiting page', (tester) async {
    await open(tester);
    withSong();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('tv-bar'))).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(const Key('tv-fit'))).dy));
    expect(server.display.file, isNotNull);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-sure')), findsOneWidget, reason: 'one press too many does not end it');
    expect(server.display.file, isNotNull);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('tv-sure')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(server.display.file, isNotNull, reason: 'too long ago to count');
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.display.file, isNull);
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    await close(tester);
  });
}
