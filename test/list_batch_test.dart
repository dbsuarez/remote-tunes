import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/theme/fade_transitions.dart';
import 'package:remote_tunes/core/widgets/scrolling_text.dart';
import 'package:remote_tunes/core/widgets/swipe_songs.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:remote_tunes/features/music/lyrics_view.dart';
import 'package:remote_tunes/features/music/song_info_dialog.dart';
import 'package:remote_tunes/features/player/eq/equalizer_controller.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'helpers/fake_audio_backend.dart';
import 'helpers/memory_eq_store.dart';

void main() {
  group('a swipe on Now Playing', () {
    final turns = <String>[];

    Future<void> open(WidgetTester tester, {bool enabled = true}) async {
      turns.clear();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SwipeSongs(
            enabled: enabled,
            onNext: () => turns.add('next'),
            onPrevious: () => turns.add('previous'),
            child: Column(children: [
              const SizedBox(key: Key('cover'), width: 400, height: 200),
              Slider(value: 0.5, onChanged: (_) {}),
            ]),
          ),
        ),
      ));
    }

    testWidgets('left is next, right is previous, slow or quick', (tester) async {
      await open(tester);
      await tester.fling(find.byKey(const Key('cover')), const Offset(-200, 0), 1000, warnIfMissed: false);
      await tester.timedDrag(find.byKey(const Key('cover')), const Offset(150, 0), const Duration(seconds: 2),
          warnIfMissed: false);
      expect(turns, ['next', 'previous']);
    });

    testWidgets('a nudge, a drag on the progress bar, or the setting off does nothing', (tester) async {
      await open(tester);
      await tester.timedDrag(find.byKey(const Key('cover')), const Offset(-40, 0), const Duration(seconds: 1),
          warnIfMissed: false);
      await tester.drag(find.byType(Slider), const Offset(-200, 0));
      expect(turns, isEmpty);
      await open(tester, enabled: false);
      await tester.fling(find.byKey(const Key('cover')), const Offset(-200, 0), 1000, warnIfMissed: false);
      expect(turns, isEmpty);
    });
  });

  group('the artist and album line', () {
    Future<ScrollPosition> open(WidgetTester tester, String text) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 200, child: ScrollingText(text)))));
      await tester.pump();
      return tester.state<ScrollableState>(find.byType(Scrollable)).position;
    }

    testWidgets('slides to its end and back when it does not fit', (tester) async {
      final at = await open(tester, 'A rather long artist name · and a very long album title indeed');
      expect(at.maxScrollExtent, greaterThan(100));
      expect(at.pixels, 0);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(at.pixels, greaterThan(10));
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(at.pixels, closeTo(at.maxScrollExtent, 1));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(at.pixels, lessThan(at.maxScrollExtent));
      // A new song starts at the beginning.
      await open(tester, 'Another long one that again will not fit into the width given');
      expect(at.pixels, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a short one sits still in the middle', (tester) async {
      final at = await open(tester, 'A · B');
      expect(at.maxScrollExtent, 0);
      await tester.pump(const Duration(seconds: 10));
      expect(at.pixels, 0);
      expect(tester.getCenter(find.text('A · B')).dx, closeTo(100, 1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('Edit info shows where the file is', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSongInfoDialog(
              context, const RemoteSong(id: 1, title: 'A', artist: 'B', album: 'C', durationSeconds: 1),
              location: '/storage/emulated/0/Music/rock/a.mp3'),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('/storage/emulated/0/Music/rock/a.mp3'), findsOneWidget);
  });

  testWidgets('full-screen lyrics show the cover beside the title, and follow the song', (tester) async {
    final cover = ValueNotifier<Widget>(const SizedBox(key: Key('first'), width: 200, height: 200));
    await tester.pumpWidget(MaterialApp(
      home: LyricsLightbox(
        controller: LyricsController((_) async => throw UnimplementedError()),
        tick: ValueNotifier(const LyricsTick(songId: 1, title: 'Song', artist: 'Band', positionSeconds: 0, isPlaying: false)),
        cover: cover,
      ),
    ));
    final picture = tester.getRect(find.byKey(const Key('lyrics-cover')));
    expect((picture.width, picture.height), (48, 48));
    expect(picture.right, lessThan(tester.getTopLeft(find.text('Song')).dx));
    cover.value = const SizedBox(key: Key('second'), width: 200, height: 200);
    await tester.pump();
    expect(find.byKey(const Key('second')), findsOneWidget);
  });

  testWidgets('the group list counts the sounds, and says of how many while some are missing', (tester) async {
    tester.view.physicalSize = const Size(400, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: MemoryAmbienceStore());
    await c.addFile('rain', '/d/rain.mp3');
    await tester.pumpWidget(MaterialApp(home: AmbienceView(controls: c)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('amb-title')));
    await tester.pumpAndSettle();
    Finder under(String page, String words) =>
        find.descendant(of: find.byKey(ValueKey('amb-cat-$page')), matching: find.text(words));
    final rain = c.state.sounds.where((s) => s.category == 'Rain').length;
    expect(under('Rain', '1 of $rain sounds'), findsOneWidget);
    expect(under('Noise', '6 sounds'), findsOneWidget, reason: 'all there');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a page fades in when the tab changes, and keeps what it held', (tester) async {
    Future<void> show(int tab) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: FadeOnChange(token: tab, child: const TextField(key: Key('typed'))))));
    await show(0);
    await tester.enterText(find.byKey(const Key('typed')), 'kept');
    await show(1);
    await tester.pump(const Duration(milliseconds: 60));
    final fade = tester.widget<FadeTransition>(
        find.ancestor(of: find.byKey(const Key('typed')), matching: find.byType(FadeTransition)).first);
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
  });

  test('the equalizer is applied again whenever music begins', () async {
    final backend = FakeAudioBackend();
    final engine = QueuePlaybackEngine(backend: backend, fileExists: (_) => true);
    final equalizer = _Counting(backend);
    final sub = applyEqualizerWhenMusicBegins(equalizer, engine);
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));
    await engine.playSongs(const [PlayableSong(id: 1, title: 'A', artist: 'B', album: 'C', filePath: '/a.mp3', durationSeconds: 9)]);
    await settle();
    expect(equalizer.applied, 1);
    await engine.seek(2);
    await settle();
    expect(equalizer.applied, 1, reason: 'still playing');
    await engine.pause();
    await settle();
    await engine.play();
    await settle();
    expect(equalizer.applied, 2);
    await sub.cancel();
    await engine.dispose();
  });
}

class _Counting extends EqualizerController {
  _Counting(FakeAudioBackend backend) : super(backend: backend, store: MemoryEqStore(), outputRoute: () async => 'speaker');
  var applied = 0;
  @override
  Future<void> reapply() async => applied++;
}
