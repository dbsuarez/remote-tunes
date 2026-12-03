import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/widgets/empty_state.dart';
import 'package:remote_tunes/features/ambience/ambience_commands.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

/// A player that says what it was asked, and tells ambience as the real one's states would.
class _Player implements AmbienceMusicLink {
  String title = 'Song';
  bool playing = false;
  double volume = 0.8;
  AmbienceController? ambience;

  @override
  AmbienceMusic get now => AmbienceMusic(title: title, artist: 'Band', playing: playing, volume: volume);

  @override
  Future<void> play() async {
    playing = true;
    await ambience?.musicStarted();
  }

  @override
  Future<void> pause() async {
    if (!playing) return;
    playing = false;
    await ambience?.musicStopped();
  }

  @override
  Future<void> setVolume(double v) async => volume = v;
}

void main() {
  late FakeEngine engine;
  late _Player player;

  AmbienceController make({DateTime Function()? now}) {
    final c = AmbienceController(
      engine: engine,
      files: FakeFiles(),
      store: MemoryAmbienceStore(),
      music: player,
      now: now,
      // As the app does it: only a playing player is paused (not awaited, as its news comes later).
      pauseMusic: () async {
        if (!player.playing) return;
        player.playing = false;
      },
    );
    player.ambience = c;
    return c;
  }

  setUp(() {
    engine = FakeEngine();
    player = _Player();
  });

  group('the song and the sounds', () {
    test('started from here, the song plays along with the sounds, whichever came first', () async {
      final c = make();
      await c.setActive('white-noise', true);
      await c.toggleMusic();
      expect((player.playing, c.state.playing, c.layered), (true, true, true));
      await c.setActive('pink-noise', true);
      expect(player.playing, isTrue);
      await c.setActive('white-noise', false);
      await c.setActive('pink-noise', false);
      await c.setActive('brown-noise', true);
      expect(player.playing, isTrue, reason: 'the song goes on underneath');
      c.dispose();
    });

    test('started elsewhere, the song stops the sounds; and sounds started later pause it', () async {
      final c = make();
      await c.setActive('white-noise', true);
      await player.play(); // the player's own button
      expect(c.state.playing, isFalse);
      expect(player.playing, isTrue);
      await c.setActive('pink-noise', true);
      expect(player.playing, isFalse);
      c.dispose();
    });

    test('paused and started again elsewhere, they no longer play together', () async {
      final c = make();
      await c.setActive('white-noise', true);
      await c.toggleMusic();
      await c.toggleMusic();
      expect((player.playing, c.state.playing, c.layered), (false, true, false));
      await player.play();
      expect(c.state.playing, isFalse);
      c.dispose();
    });

    test('Stop silences both', () async {
      final c = make();
      await c.setActive('white-noise', true);
      await c.toggleMusic();
      await c.stop();
      expect((player.playing, c.state.playing, c.layered), (false, false, false));
      c.dispose();
    });

    test('a sound that plays alone and the song put each other out', () async {
      final c = make();
      await c.setSoundFlag('beat-focus', ambienceFlagAlone, true);
      await c.toggleMusic();
      await c.setActive('beat-focus', true);
      expect(player.playing, isFalse);
      await c.toggleMusic();
      expect(player.playing, isTrue);
      expect(c.state.active, isEmpty);
      c.dispose();
    });

    test('set to always play together, nothing stops the other', () async {
      final c = make();
      await c.setMusicOptions(together: true);
      await player.play(); // from the player's own button
      await c.setActive('white-noise', true);
      expect((player.playing, c.state.playing), (true, true));
      await player.pause();
      await player.play();
      expect(c.state.playing, isTrue);
      await c.setSoundFlag('beat-focus', ambienceFlagAlone, true);
      await c.setActive('beat-focus', true);
      expect(player.playing, isFalse, reason: 'a sound that plays alone still does');
      await player.play();
      expect(c.state.playing, isFalse);
      c.dispose();
    });

    test('set to stop the sounds only, the song carries on past Stop and the timer', () {
      fakeAsync((async) {
        final start = DateTime(2026, 12, 1, 20);
        final c = make(now: () => start.add(async.elapsed));
        c.setMusicOptions(stopSong: false);
        c.setActive('white-noise', true);
        async.flushMicrotasks();
        c.toggleMusic();
        async.flushMicrotasks();
        c.stop();
        async.flushMicrotasks();
        expect((player.playing, c.state.playing), (true, false));
        c.setActive('white-noise', true);
        c.setTimer(10);
        async.elapse(const Duration(minutes: 11));
        expect((player.playing, c.state.playing), (true, false));
        c.dispose();
      });
    });

    test('both choices are remembered', () async {
      final store = MemoryAmbienceStore();
      final c = AmbienceController(engine: engine, files: FakeFiles(), store: store);
      await c.setMusicOptions(together: true, stopSong: false);
      final again = AmbienceController(engine: engine, files: FakeFiles(), store: store);
      await again.load();
      expect((again.playTogether, again.stopPausesSong), (true, false));
      c.dispose();
      again.dispose();
    });

    test('an empty queue does nothing', () async {
      player.title = '';
      final c = make();
      await c.toggleMusic();
      expect(player.playing, isFalse);
      c.dispose();
    });

    test('the sleep timer ends both, also with only the song on', () {
      for (final sounds in [true, false]) {
        fakeAsync((async) {
          player = _Player();
          engine = FakeEngine();
          final start = DateTime(2026, 12, 1, 20);
          final c = make(now: () => start.add(async.elapsed));
          if (sounds) c.setActive('white-noise', true);
          async.flushMicrotasks();
          c.toggleMusic();
          async.flushMicrotasks();
          c.setTimer(10);
          async.elapse(const Duration(minutes: 9));
          expect(player.playing, isTrue);
          async.elapse(const Duration(minutes: 2));
          expect(player.playing, isFalse, reason: 'sounds: $sounds');
          expect(c.state.playing, isFalse);
          c.dispose();
        });
      }
    });

    test('the other phone sees it and can work it', () async {
      final c = make();
      var answer = await runAmbienceCommand(c, {'op': 'music'});
      final there = AmbienceState.fromJson(answer['state']);
      expect((there.music!.title, there.music!.playing), ('Song', true));
      answer = await runAmbienceCommand(c, {'op': 'musicVolume', 'volume': 0.3});
      expect(player.volume, 0.3);
      expect(AmbienceState.fromJson(const {'sounds': []}).music, isNull, reason: 'an older Player');
      c.dispose();
    });
  });

  group('the tile', () {
    Future<AmbienceController> open(WidgetTester tester, {Size size = const Size(400, 900), bool selected = true}) async {
      final c = make();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await c.load();
      await tester.pumpWidget(MaterialApp(home: AmbienceView(controls: c)));
      await tester.pump();
      if (selected) {
        await tester.tap(find.byKey(const Key('amb-selected')));
        await tester.pumpAndSettle();
      }
      return c;
    }

    Future<void> close(WidgetTester tester, AmbienceController c) async {
      await c.stop();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      c.dispose();
    }

    testWidgets('is on Selected, plays and pauses the song, and sets its volume', (tester) async {
      final c = await open(tester, selected: false);
      expect(find.byKey(const Key('amb-music')), findsNothing, reason: 'not on Ready');
      await tester.tap(find.byKey(const Key('amb-selected')));
      await tester.pumpAndSettle();
      expect(find.text('Song · Band'), findsOneWidget);
      await tester.tap(find.byKey(const Key('amb-music')));
      await tester.pumpAndSettle();
      expect(player.playing, isTrue);
      expect(find.byKey(const Key('amb-music-pause')), findsOneWidget);
      await tester.drag(find.byKey(const Key('amb-music-volume')), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(player.volume, 0);
      await tester.tap(find.byKey(const Key('amb-music')));
      await tester.pumpAndSettle();
      expect(player.playing, isFalse);
      await tester.fling(find.byKey(const Key('amb-pages')), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-music')), findsNothing, reason: 'only on Selected');
      await close(tester, c);
    });

    testWidgets('on Selected the song and the sounds are two groups with a line between them', (tester) async {
      final c = await open(tester);
      expect(find.byKey(const Key('amb-music')), findsOneWidget);
      expect(find.byKey(const Key('amb-selected-divider')), findsOneWidget);
      expect(find.text('Sounds'), findsNothing);
      expect(find.text('Music'), findsNothing);
      expect(find.byKey(const Key('amb-clear-all')), findsNothing, reason: 'no sound is on');
      expect(find.byKey(const Key('empty-animation')), findsOneWidget);
      // In the middle of the room left under the line, not squeezed up against it.
      final line = tester.getCenter(find.byKey(const Key('amb-selected-divider')));
      final pages = tester.getRect(find.byKey(const Key('amb-pages')));
      final block = tester.getCenter(find.byType(EmptyStateAnimation));
      expect(block.dx, closeTo(pages.center.dx, 1));
      expect(block.dy, closeTo((line.dy + pages.bottom) / 2, 6));
      await close(tester, c);
    });

    testWidgets('the menu sets how the song and sounds behave', (tester) async {
      final c = make();
      await c.load();
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: AmbienceView(
          controls: c,
          owner: AmbienceOwner(
            pickFile: () async => null,
            addFile: c.addFile,
            addOwnSound: c.addOwnSound,
            removeFile: c.removeFile,
            setMaxVolume: c.setMaxVolume,
            musicOptions: () => (together: c.playTogether, stopSong: c.stopPausesSong),
            setMusicOptions: c.setMusicOptions,
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(find.byKey(const Key('amb-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-music-options')));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('amb-together'))).value, isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('amb-stop-song'))).value, isTrue);
      await tester.tap(find.byKey(const Key('amb-together')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('amb-stop-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-stop-song')));
      await tester.pumpAndSettle();
      expect((c.playTogether, c.stopPausesSong), (true, false));
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });

    testWidgets('says so when the queue is empty, and fits a narrow phone', (tester) async {
      player.title = '';
      final c = await open(tester, size: const Size(320, 560));
      expect(find.text('Nothing in the queue'), findsOneWidget);
      expect(find.byKey(const Key('amb-music-volume')), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });
  });
}
