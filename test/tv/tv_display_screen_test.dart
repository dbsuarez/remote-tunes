import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
