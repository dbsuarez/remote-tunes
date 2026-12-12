import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/backdrop_fit.dart';
import 'package:remote_tunes/features/karaoke/camera_backdrop.dart';
import 'package:remote_tunes/features/karaoke/lyric_look.dart';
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
    expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, lessThan(420));
    expect(find.byKey(const Key('stage-controls')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, greaterThan(420), reason: 'it hides by itself');
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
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
    await open(tester, size: const Size(900, 1100));
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-plain')));
    await tester.ensureVisible(find.byKey(const Key('bd-dim')));
    await tester.pumpAndSettle();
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

  testWidgets('the words as two lines at the bottom: no dark over the whole screen, only a band, and the pairs of lines follow the song', (tester) async {
    LyricLook.current.value = const LyricLook(style: LyricStyle.original, flow: false);
    addTearDown(() => LyricLook.current.value = const LyricLook());
    SharedPreferences.setMockInitialValues({karaokeLyricStyleKey: 'original', karaokeLyricFlowKey: false});
    backdrop = const StageBackdrop(kind: BackdropKind.plain, layout: StageLayout.twoLines, dim: 0.6, holdMs: 0);
    await open(tester);
    expect(find.byKey(const Key('stage-two-lines')), findsOneWidget);
    expect(find.byKey(const Key('stage-dim')), findsNothing, reason: 'the picture or video is not dimmed');
    expect(find.text('Second line', findRichText: true), findsWidgets);
    expect(find.text('Third line', findRichText: true), findsNothing);
    // At the bottom of the screen (the screen is 420 high), not in the middle.
    expect(tester.getBottomLeft(find.byKey(const Key('stage-two-lines'))).dy, greaterThan(360));
    expect(tester.getTopLeft(find.byKey(const Key('stage-two-lines'))).dy, greaterThan(250));
    final band = tester.widget<Container>(find.byKey(const Key('stage-two-lines'))).decoration! as BoxDecoration;
    expect(band.color!.a, closeTo(0.6, 0.01), reason: 'the darkness chosen is the darkness of the band');
    position.value = 4500;
    await tester.pumpAndSettle();
    expect(find.text('Third line', findRichText: true), findsWidgets);
    expect(find.text('Fourth line', findRichText: true), findsWidgets);
    expect(find.text('Second line', findRichText: true), findsNothing, reason: 'the next pair has come');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the sheet chooses between the whole song and the two lines', (tester) async {
    await open(tester, size: const Size(900, 1100));
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-layout-two')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-layout-two')));
    await tester.pumpAndSettle(); // the choices of the two lines make the sheet longer
    await tester.ensureVisible(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.layout, StageLayout.twoLines);
    expect(find.byKey(const Key('stage-two-lines')), findsOneWidget);
    // The bar shows again for a few seconds after the sheet closes.
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-layout-scroll')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-layout-scroll')));
    await tester.ensureVisible(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.layout, StageLayout.scroll);
    expect(find.byKey(const Key('stage-two-lines')), findsNothing);
  });

  test('how a picture is placed is remembered, kept within limits, and what was saved before is where it starts', () async {
    await const StageBackdrop(kind: BackdropKind.picture, path: '/p.jpg', fit: BackdropFit.whole, zoom: 2.5, dx: -0.3, dy: 0.2).save();
    final b = await StageBackdrop.load();
    expect((b.fit, b.zoom, b.dx, b.dy), (BackdropFit.whole, 2.5, -0.3, 0.2));
    expect(b.isPlaced, isFalse);
    final odd = StageBackdrop.fromJson({'k': 'picture', 'p': '/p.jpg', 'z': 99, 'x': 'nope', 'y': -99, 'f': 'weird'});
    expect((odd.zoom, odd.dx, odd.dy, odd.fit), (5.0, 0.0, -StageBackdrop.moveMost, BackdropFit.fill));
    final old = StageBackdrop.fromJson({'k': 'picture', 'p': '/p.jpg'});
    expect(old.isPlaced, isTrue);
    expect(const StageBackdrop().copyWith(zoom: 0.01).zoom, StageBackdrop.zoomRange.min);
  });

  testWidgets('a picture is zoomed and moved as asked; the moving colours have nothing to place', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> show(StageBackdrop b) => tester.pumpWidget(MaterialApp(home: SizedBox(width: 800, height: 400, child: StageBackdropView(backdrop: b))));
    await show(const StageBackdrop(kind: BackdropKind.asset, path: 'assets/backgrounds/dusk.jpg'));
    expect(find.byKey(const Key('stage-placed')), findsNothing, reason: 'where it starts, nothing is done to it');
    await show(const StageBackdrop(kind: BackdropKind.asset, path: 'assets/backgrounds/dusk.jpg', zoom: 2, dx: 0.1, dy: -0.25));
    final t = tester.widget<Transform>(find.byKey(const Key('stage-placed'))).transform;
    expect(t.getMaxScaleOnAxis(), closeTo(2, 1e-6));
    expect(t.getTranslation().x, closeTo(80, 1e-6), reason: 'a tenth of the width');
    expect(t.getTranslation().y, closeTo(-100, 1e-6), reason: 'a quarter of the height');
    await show(const StageBackdrop(kind: BackdropKind.plain, zoom: 3));
    expect(find.byKey(const Key('stage-placed')), findsNothing);
  });

  testWidgets('the frame: it marks what is seen; pinch to zoom, drag to move, fill, show whole, reset, preview, and Done gives the placement (Cancel gives nothing)', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    StageBackdrop? result;
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push<StageBackdrop>(MaterialPageRoute(builder: (_) => const BackdropFitScreen(backdrop: StageBackdrop(kind: BackdropKind.asset, path: 'assets/backgrounds/dusk.jpg'))));
            closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fit-hint')), findsOneWidget);
    expect(find.byKey(const Key('fit-frame')), findsOneWidget, reason: 'the frame over the whole picture');
    expect(find.byKey(const Key('fit-seen')), findsOneWidget);

    Future<double> scaleInPreview() async {
      await tester.tap(find.byKey(const Key('fit-preview')));
      await tester.pumpAndSettle();
      expect(find.text('This is how the words will look', findRichText: true), findsWidgets, reason: 'the words are shown on the result');
      final t = find.byKey(const Key('stage-placed'));
      final v = t.evaluate().isEmpty ? 1.0 : tester.widget<Transform>(t).transform.getMaxScaleOnAxis();
      await tester.tap(find.byKey(const Key('fit-back')));
      await tester.pumpAndSettle();
      return v;
    }

    Future<double> shiftInPreview() async {
      await tester.tap(find.byKey(const Key('fit-preview')));
      await tester.pumpAndSettle();
      final t = find.byKey(const Key('stage-placed'));
      final v = t.evaluate().isEmpty ? 0.0 : tester.widget<Transform>(t).transform.getTranslation().x;
      await tester.tap(find.byKey(const Key('fit-back')));
      await tester.pumpAndSettle();
      return v;
    }

    expect(await scaleInPreview(), 1.0, reason: 'where it starts, nothing is done to it');
    // Two fingers apart: zoomed in (the frame gets smaller).
    final a = await tester.startGesture(const Offset(350, 190), pointer: 1);
    final b = await tester.startGesture(const Offset(450, 190), pointer: 2);
    await a.moveTo(const Offset(250, 190));
    await b.moveTo(const Offset(550, 190));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(await scaleInPreview(), greaterThan(1.5));
    // One finger moves the frame: it shows more of the right, so the picture goes left.
    final before = await shiftInPreview();
    await tester.dragFrom(const Offset(400, 190), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(await shiftInPreview(), lessThan(before - 20));
    // Reset puts it back.
    await tester.tap(find.byKey(const Key('fit-reset')));
    await tester.pumpAndSettle();
    expect(await scaleInPreview(), 1.0);
    // Show whole, then Done.
    await tester.tap(find.byKey(const Key('fit-whole')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fit-done')));
    await tester.pumpAndSettle();
    expect(result!.zoom, lessThan(1), reason: 'the whole picture is seen, smaller, with bars where it does not fill');
    expect(closed, isTrue);
    // Cancel gives nothing.
    closed = false;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fit-cancel')));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  group('the frame and the placement it stands for', () {
    const media = Size(1920, 1080);

    test('fill is the frame that just covers the screen, and it is where a picture starts', () {
      for (final aspect in [9 / 20, 20 / 9, 1.0]) {
        final f = CropFrame.fill(media, aspect);
        final b = f.applyTo(const StageBackdrop(kind: BackdropKind.picture, path: 'x'), media, aspect);
        expect(b.isPlaced, isTrue, reason: 'aspect $aspect');
        final back = CropFrame.of(b, media, aspect);
        expect([back.cx, back.cy, back.w].map((e) => e.toStringAsFixed(4)), [f.cx, f.cy, f.w].map((e) => e.toStringAsFixed(4)));
      }
    });

    test('a frame turns into a placement and back, for any size and place of it', () {
      const aspect = 9 / 20;
      final wide = CropFrame.fill(media, aspect).w;
      for (final f in [CropFrame(0.3, 0.6, wide / 2), CropFrame(0.8, 0.2, wide / 4), CropFrame(0.5, 0.5, wide * 1.4)]) {
        final b = f.applyTo(const StageBackdrop(kind: BackdropKind.picture, path: 'x'), media, aspect);
        final back = CropFrame.of(b, media, aspect);
        expect([back.cx, back.cy, back.w].map((e) => e.toStringAsFixed(3)), [f.cx, f.cy, f.w].map((e) => e.toStringAsFixed(3)));
      }
    });

    test('a smaller frame is zoomed in; the frame can never be zoomed past the limits', () {
      const aspect = 20 / 9;
      final fill = CropFrame.fill(media, aspect);
      final b = CropFrame(0.5, 0.5, fill.w / 2).applyTo(const StageBackdrop(kind: BackdropKind.picture, path: 'x'), media, aspect);
      expect(b.zoom, closeTo(2, 0.01));
      final tiny = CropFrame(0.5, 0.5, 0.0001).clamped(media, aspect);
      expect(tiny.w, closeTo(fill.w / StageBackdrop.zoomRange.max, 1e-9));
    });

    test('show whole is a frame that holds all of the picture', () {
      const aspect = 9 / 20;
      final whole = CropFrame.whole(media, aspect);
      expect(whole.w, greaterThanOrEqualTo(1.0));
      expect(whole.height(media, aspect), greaterThanOrEqualTo(1.0));
    });
  });

  testWidgets('the sheet opens the preview for a picture (not for the moving colours), and a new picture starts in its place', (tester) async {
    await open(tester, size: const Size(900, 1100));
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bd-fit')), findsNothing, reason: 'the plain background has nothing to place');
    await tester.tap(find.byKey(const Key('bd-dusk')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-fit')));
    await tester.tap(find.byKey(const Key('bd-fit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fit-hint')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fit-whole')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fit-done')));
    await tester.pumpAndSettle();
    expect(find.textContaining('(changed)'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('bd-done')));
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.zoom, lessThan(1));
    // Another picture starts where a picture starts.
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-glow')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-done')));
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(backdrop.isPlaced, isTrue);
  });

  test('the layout is remembered with the background', () async {
    await const StageBackdrop(kind: BackdropKind.video, path: '/v/c.mp4', layout: StageLayout.twoLines).save();
    final b = await StageBackdrop.load();
    expect(b.layout, StageLayout.twoLines);
    expect(StageBackdrop.fromJson({'k': 'plain'}).layout, StageLayout.scroll, reason: 'what was saved before has no layout');
    expect(StageBackdrop.fromJson({'k': 'plain', 'l': 'nonsense'}).layout, StageLayout.scroll);
  });

  test('the background is remembered, and a damaged choice falls back to the colours', () async {
    await const StageBackdrop(kind: BackdropKind.video, path: '/v/clip.mp4', dim: 0.7).save();
    final b = await StageBackdrop.load();
    expect((b.kind, b.path, b.dim), (BackdropKind.video, '/v/clip.mp4', 0.7));
    expect(StageBackdrop.fromJson({'k': 'video'}).kind, BackdropKind.aurora, reason: 'a video with no file');
    expect(StageBackdrop.fromJson('nonsense').kind, BackdropKind.aurora);
    expect(StageBackdrop.fromJson({'k': 'plain', 'd': 5}).dim, 0.9);
  });

  test('the camera is remembered, front or back (front when it is not said)', () {
    final back = StageBackdrop.fromJson(const StageBackdrop(kind: BackdropKind.camera, path: 'back', dim: 0.3).toJson());
    expect((back.kind, back.path, back.dim), (BackdropKind.camera, 'back', 0.3));
    expect(StageBackdrop.fromJson({'k': 'camera'}).path, 'front');
    expect(StageBackdrop.fromJson({'k': 'camera', 'p': 'sideways'}).path, 'front');
    expect(const StageBackdrop(kind: BackdropKind.camera, path: 'front').hasMedia, isFalse, reason: 'nothing to fit and move');
  });

  testWidgets('the sheet puts the camera behind the words; with no camera the moving colours show', (tester) async {
    final was = CameraBackdrop.cameras;
    CameraBackdrop.cameras = () async => [];
    addTearDown(() => CameraBackdrop.cameras = was);
    await open(tester, size: const Size(900, 1100));
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('stage-backdrop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bd-camera-back')));
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect((backdrop.kind, backdrop.path), (BackdropKind.camera, 'back'));
    final cam = tester.widget<CameraBackdrop>(find.byType(CameraBackdrop));
    expect(cam.front, isFalse);
    expect(find.descendant(of: find.byType(CameraBackdrop), matching: find.byType(AnimatedBuilder)), findsWidgets, reason: 'the colours while there is no camera');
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      for (final k in ['karaoke-play', 'karaoke-tempo', 'karaoke-key', 'stage-songs', 'stage-backdrop', 'stage-close']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-position')), findsOneWidget, reason: 'back on the normal screen');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a song picked on the full screen shows its own words when it is loaded (it does not stay loading)', (tester) async {
      final engine = FakeKaraokeEngine();
      final dir = Directory.systemTemp.createTempSync('rt_k_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = File('${dir.path}/One_Song.mid')..writeAsBytesSync(song().bytes);
      final b = File('${dir.path}/Two_Song.mid')..writeAsBytesSync(song().bytes);
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: a.path,
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: song().bytes,
          songs: [a.path, b.path],
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('karaoke-full')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      await tester.tap(find.byKey(const Key('stage-songs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('stage-song-${b.path}')));
      // Reading the file and starting the sounds take a little real time.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the new song is loaded');
      expect(find.byKey(const Key('stage-current')), findsOneWidget, reason: 'its words are shown');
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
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
  group('the picture and video chooser outside karaoke', () {
    testWidgets('is there when the app provides a file browser, and not otherwise', (tester) async {
      Future<String?> Function(Set<String>, String)? got;
      Future<String?> Function(Set<String>, String)? none;
      await tester.pumpWidget(ProviderScope(
        overrides: [backdropFilePickerProvider.overrideWithValue((context, ext, title) async => '$title/${ext.length}')],
        child: Builder(builder: (c) {
          got = backdropPickerFor(c);
          return const SizedBox();
        }),
      ));
      expect(await got!({'jpg'}, 'Pick'), 'Pick/1');
      await tester.pumpWidget(Builder(builder: (c) {
        none = backdropPickerFor(c); // no ProviderScope at all
        return const SizedBox();
      }));
      expect(none, isNull);
      await tester.pumpWidget(ProviderScope(child: Builder(builder: (c) {
        none = backdropPickerFor(c);
        return const SizedBox();
      })));
      expect(none, isNull, reason: 'the web page has no browser');
    });
  });
  group('the name of the song at the start', () {
    testWidgets('the title (big) and the artist under it show at the start and are gone later', (tester) async {
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LyricStage(lines: lines(), position: position, backdrop: backdrop, onBackdrop: (_) {}, onClose: () {}, introTitle: 'Big Song', introArtist: 'The Band'),
        ),
      ));
      await tester.pump();
      double opacity() => tester.widget<AnimatedOpacity>(find.byKey(const Key('stage-intro'))).opacity;
      expect(find.text('Big Song', findRichText: true), findsWidgets);
      expect(find.text('The Band', findRichText: true), findsWidgets);
      expect(tester.getCenter(find.text('Big Song', findRichText: true).first).dy, lessThan(tester.getCenter(find.text('The Band', findRichText: true).first).dy), reason: 'the artist is under the title');
      expect(opacity(), 1);
      position.value = 9000;
      await tester.pump();
      expect(opacity(), 0);
    });
  });

  group('jumping to a line', () {
    Future<List<int>> host(WidgetTester tester) async {
      final seeks = <int>[];
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LyricStage(lines: lines(), position: position, backdrop: backdrop, onBackdrop: (_) {}, onClose: () {}, title: 'A Song', onSeek: seeks.add),
        ),
      ));
      await tester.pump();
      await tester.pump();
      return seeks;
    }

    Finder line() => find.text('Second line', findRichText: true).last;

    testWidgets('a double tap jumps and a single tap brings up the bar', (tester) async {
      final seeks = await host(tester);
      await tester.tap(line());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(seeks, isEmpty);
      expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, lessThan(420), reason: 'the bar is up');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(line());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(line());
      await tester.pumpAndSettle();
      expect(seeks, [2]);
    });

    testWidgets('the button in the bar goes to single tap (a tap jumps) and then off', (tester) async {
      final seeks = await host(tester);
      await tester.longPress(find.byKey(const Key('stage-tap')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stage-tapseek')));
      await tester.pumpAndSettle();
      await tester.tap(line());
      await tester.pumpAndSettle();
      expect(seeks, [2]);
      await tester.tap(find.byKey(const Key('stage-tapseek')));
      await tester.pumpAndSettle();
      await tester.tap(line());
      await tester.pumpAndSettle();
      expect(seeks, [2], reason: 'off: nothing more');
    });
  });
  group('the player and the karaoke have their own backgrounds', () {
    test('each way up of each keeps its own, and the player shows the karaoke one until it has its own', () async {
      SharedPreferences.setMockInitialValues({});
      const k = StageBackdrop(kind: BackdropKind.aurora, dim: 0.2);
      const pl = StageBackdrop(kind: BackdropKind.plain, dim: 0.7);
      await k.save();
      expect((await StageBackdrop.load(player: true)).dim, 0.2, reason: 'nothing of its own yet');
      await pl.save(player: true);
      await pl.save(portrait: true, player: true);
      expect((await StageBackdrop.load(player: true)).dim, 0.7);
      expect((await StageBackdrop.load(portrait: true, player: true)).dim, 0.7);
      expect((await StageBackdrop.load()).dim, 0.2, reason: 'the karaoke one is untouched');
      expect((await StageBackdrop.load(portrait: true)).dim, 0.2);
    });
  });
  testWidgets('the two lines at the bottom rise above the bar while it is up, and come back down', (tester) async {
    backdrop = const StageBackdrop(kind: BackdropKind.plain, layout: StageLayout.twoLines);
    await open(tester, size: const Size(400, 800));
    final down = tester.getBottomLeft(find.byKey(const Key('stage-two-lines'))).dy;
    await tester.tap(find.byKey(const Key('stage-tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final barTop = tester.getTopLeft(find.byKey(const Key('stage-close'))).dy;
    expect(tester.getBottomLeft(find.byKey(const Key('stage-two-lines'))).dy, lessThanOrEqualTo(barTop + 1), reason: 'not under the bar');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(const Key('stage-two-lines'))).dy, down);
  });
  testWidgets('a tall bar (rows of controls) is fully out of sight while hidden', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backdrop = const StageBackdrop(kind: BackdropKind.plain, layout: StageLayout.twoLines);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LyricStage(
          lines: lines(),
          position: position,
          backdrop: backdrop,
          onBackdrop: (_) {},
          onClose: () {},
          title: 'A Song',
          controls: const SizedBox(key: Key('tall-controls'), height: 220),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('stage-close'))).dy, greaterThanOrEqualTo(800));
    expect(tester.getTopLeft(find.byKey(const Key('tall-controls'))).dy, greaterThanOrEqualTo(800));
  });

  for (final (label, portrait, size) in [('upright', true, const Size(400, 800)), ('sideways', false, const Size(900, 420))]) {
    testWidgets('the cover header ($label): the small cover on the left, the name and the artist beside it', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          stagePartsProvider.overrideWithValue((upright: StageParts.standardUpright, sideways: StageParts.standardUpright)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: LyricStage(
              lines: lines(),
              position: position,
              backdrop: backdrop,
              onBackdrop: (_) {},
              onClose: () {},
              portrait: portrait,
              cover: const ColoredBox(color: Colors.red),
              introTitle: 'Killing in the Name',
              introArtist: 'Rage',
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final cover = tester.getRect(find.descendant(of: find.byKey(const Key('stage-cover')), matching: find.byType(FittedBox)));
      final title = tester.getRect(find.text('Killing in the Name'));
      final artist = tester.getRect(find.text('Rage'));
      expect(cover.size, const Size(48, 48));
      expect(cover.right, lessThan(title.left), reason: 'the cover is on the left');
      expect(artist.top, greaterThan(title.top), reason: 'the artist under the title');
      expect(artist.left, title.left);
      expect(title.top, lessThan(cover.bottom));
    });
  }

  group('the words go while nobody sings', () {
    const lines = [
      StageLine([StageWord(0, 'one '), StageWord(1000, 'two')]),
      StageLine([StageWord(21000, 'three '), StageWord(22000, 'four')]),
    ];

    test('in a long stretch and after the last word; never with lines timed as a whole', () {
      expect(wordRests(lines, 10000), [(from: 4000, to: 16000), (from: 26000, to: null)]);
      expect(wordRests(lines, 30000), [(from: 26000, to: null)]);
      expect(wordRests(lines, 0), isEmpty);
      expect(wordRests([StageLine.whole(0, 'one'), StageLine.whole(60000, 'two')], 10000), isEmpty);
    });

    testWidgets('they fade out and come back', (tester) async {
      final at = ValueNotifier(1500);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: at, dim: 0.4, look: const LyricLook()))));
      Future<double> seen(int ms) async {
        at.value = ms;
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        return tester.widget<AnimatedOpacity>(find.byKey(const Key('stage-resting'))).opacity;
      }

      expect(await seen(2000), 1);
      expect(await seen(8000), 0);
      expect(await seen(16500), 1, reason: 'back before the 3-2-1');
      expect(await seen(24000), 1);
      expect(await seen(27000), 0, reason: 'nothing more to sing');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
