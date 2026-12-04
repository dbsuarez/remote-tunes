import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show song, FakeKaraokeEngine;
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';

List<StageLine> lines() => [
      StageLine([const StageWord(0, 'Hel'), const StageWord(500, 'lo ')]),
      StageLine.whole(2000, 'Second line'),
      StageLine.whole(4000, 'Third line'),
      StageLine.whole(6000, 'Fourth line'),
    ];

void main() {
  late ValueNotifier<int> position;
  StageBackdrop backdrop = const StageBackdrop(kind: BackdropKind.plain);
  var closed = 0;
  final picked = <Set<String>>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({'lyric_stage_backdrop': '{"k":"plain","d":0.45}'});
    position = ValueNotifier(0);
    backdrop = const StageBackdrop(kind: BackdropKind.plain);
    closed = 0;
    picked.clear();
  });

  Future<void> open(WidgetTester tester, {bool songs = true, Size size = const Size(900, 420)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => LyricStage(
            lines: lines(),
            position: position,
            backdrop: backdrop,
            onBackdrop: (b) => setState(() => backdrop = b),
            onClose: () => closed++,
            title: 'A Song',
            pickFile: (ext, title) async {
              picked.add(ext);
              return '/x/pic.jpg';
            },
            songsPanel: songs ? (ctx, close) => ListTile(key: const Key('a-song'), title: const Text('Another'), onTap: close) : null,
            controls: const Text('controls here', key: Key('stage-controls')),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  String current(WidgetTester tester) => tester.widget<Text>(find.descendant(of: find.byKey(const Key('stage-current')), matching: find.byType(Text)).last).textSpan!.toPlainText();

  testWidgets('only the words are on the screen: no bar until a tap', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('stage-current')), findsOneWidget);
    final barBottom = tester.getTopLeft(find.byKey(const Key('stage-close'))).dy;
    expect(barBottom, greaterThan(420), reason: 'the bar is below the screen');
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, lessThan(420));
    expect(find.byKey(const Key('stage-controls')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, greaterThan(420), reason: 'it hides by itself');
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stage-close')));
    expect(closed, 1);
  });

  testWidgets('the line follows the song and lights its words as they are sung', (tester) async {
    await open(tester);
    expect(current(tester), 'Hello ');
    position.value = 600;
    await tester.pump();
    expect(find.byKey(const Key('stage-current')), findsOneWidget);
    position.value = 2100;
    await tester.pumpAndSettle();
    expect(current(tester), 'Second line');
    // The line just sung stays lit and in view until the next one starts (it does not vanish), and the one before it too.
    position.value = 5000;
    await tester.pumpAndSettle();
    expect(current(tester), 'Third line');
    expect(find.text('Second line', findRichText: true), findsWidgets);
    expect(find.text('Third line', findRichText: true), findsWidgets);
    position.value = 6000;
    await tester.pumpAndSettle();
    expect(current(tester), 'Fourth line');
    expect(find.text('Third line', findRichText: true), findsWidgets, reason: 'the one just sung is still above');
  });

  testWidgets('the list of songs slides in from the button, and from the edge, and a tap outside shuts it', (tester) async {
    await open(tester);
    expect(tester.getTopLeft(find.byKey(const Key('stage-panel'))).dx, greaterThanOrEqualTo(900));
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stage-songs')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-panel'))).dx, lessThan(900));
    await tester.tap(find.byKey(const Key('stage-scrim')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-panel'))).dx, greaterThanOrEqualTo(900));
    await tester.drag(find.byKey(const Key('stage-edge')), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-panel'))).dx, lessThan(900));
    await tester.tap(find.byKey(const Key('a-song')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-panel'))).dx, greaterThanOrEqualTo(900), reason: 'choosing a song shuts the list');
  });

  testWidgets('with no list of songs there is no button and no edge', (tester) async {
    await open(tester, songs: false);
    expect(find.byKey(const Key('stage-songs')), findsNothing);
    expect(find.byKey(const Key('stage-edge')), findsNothing);
  });

  testWidgets('the background is chosen on a sheet, with how dark it is, and the files are asked for by kind', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-plain')));
    await tester.drag(find.byKey(const Key('bd-dim')), const Offset(300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.kind, BackdropKind.plain);
    expect(backdrop.dim, greaterThan(0.45));
    expect(find.byKey(const Key('stage-dim')), findsOneWidget);
    // A picture and a video.
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-picture')));
    await tester.pumpAndSettle();
    expect(picked.last, StageBackdrop.pictureExtensions);
    await tester.tap(find.byKey(const Key('bd-video')));
    await tester.pumpAndSettle();
    expect(picked.last, StageBackdrop.videoExtensions);
    await tester.tap(find.byKey(const Key('bd-dusk')));
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.kind, BackdropKind.asset);
    expect(backdrop.path, 'assets/backgrounds/dusk.jpg');
  });

  test('the background is remembered, and a damaged choice falls back to the colours', () async {
    await const StageBackdrop(kind: BackdropKind.video, path: '/v/clip.mp4', dim: 0.7).save();
    final b = await StageBackdrop.load();
    expect((b.kind, b.path, b.dim), (BackdropKind.video, '/v/clip.mp4', 0.7));
    expect(StageBackdrop.fromJson({'k': 'video'}).kind, BackdropKind.aurora, reason: 'a video with no file');
    expect(StageBackdrop.fromJson('nonsense').kind, BackdropKind.aurora);
    expect(StageBackdrop.fromJson({'k': 'plain', 'd': 5}).dim, 0.9);
  });

  testWidgets('a song with no words says so', (tester) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: LyricStage(lines: const [], position: position, backdrop: backdrop, onBackdrop: (_) {}, onClose: () {}),
    ));
    expect(find.byKey(const Key('stage-empty')), findsOneWidget);
  });

  group('in the karaoke player', () {
    testWidgets('the full-screen button shows only the words, the bar has play, speed and key, and back leaves it', (tester) async {
      final engine = FakeKaraokeEngine();
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: '/songs/My_Song.mid',
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: song().bytes,
          songs: const ['/songs/My_Song.mid', '/songs/Other_Song.mid'],
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('karaoke-full')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      expect(find.byKey(const Key('karaoke-position')), findsNothing, reason: 'nothing but the words');
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pumpAndSettle();
      for (final k in ['karaoke-play', 'karaoke-tempo', 'karaoke-key', 'stage-songs', 'stage-backdrop', 'stage-close']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-position')), findsOneWidget, reason: 'back on the normal screen');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a song picked from the list plays at once', (tester) async {
      final engine = FakeKaraokeEngine();
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: '/songs/My_Song.mid',
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: song().bytes,
          songs: const ['/songs/My_Song.mid', '/songs/Other_Song.mid'],
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('karaoke-full')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stage-songs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stage-song-/songs/Other_Song.mid')), findsOneWidget);
      // The file does not exist: it says so, and the old song was stopped.
      await tester.tap(find.byKey(const ValueKey('stage-song-/songs/Other_Song.mid')));
      // Reading the file takes real time.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(engine.calls, contains('stop'));
      expect(find.byKey(const Key('karaoke-error')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
