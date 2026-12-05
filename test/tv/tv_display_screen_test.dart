import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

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

  testWidgets('with a song: the words, and the bar is hidden until a key of the remote is pressed', (tester) async {
    await open(tester);
    withSong();
    await tester.pump();
    expect(find.byKey(const Key('tv-waiting')), findsNothing);
    expect(find.byKey(const Key('stage-current')), findsWidgets);
    expect(tester.getTopLeft(find.byKey(const Key('tv-bar'))).dy, greaterThanOrEqualTo(1080), reason: 'out of sight');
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
    expect(tester.getTopLeft(find.byKey(const Key('tv-bar'))).dy, greaterThanOrEqualTo(1080));
    expect(server.display.file, isNotNull);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.display.file, isNull);
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    await close(tester);
  });
}
