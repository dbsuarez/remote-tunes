import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_engine.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/karaoke_session.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'midi_file_test.dart' show smf;

class FakeKaraokeEngine implements KaraokeEngine {
  final calls = <String>[];
  int tick = 0;
  bool playing = false;
  bool done = false;

  /// Like the real synthesizer: its pause is a stop, and a stopped song is reported as done.
  bool doneAfterPause = false;
  int total = 480;
  Uint8List? loaded;
  String? failWith;

  /// How loud each channel's melody level is now (0 to 100; a channel not in it is at full).
  final levels = <int, int>{};

  @override
  Future<void> setChannelLevel(Set<int> channels, int level) async {
    calls.add('level ${(channels.toList()..sort()).join(',')} $level');
    levels
      ..clear()
      ..addAll({for (final c in channels) c: level});
  }

  /// Set: getting the sounds ready waits for it (a big soundfont on a slow TV).
  Completer<void>? holdPrepare;

  @override
  Future<void> prepare(SoundfontChoice choice) async {
    calls.add('prepare ${choice.kind.name}');
    if (holdPrepare case final hold?) await hold.future;
    if (failWith != null) throw KaraokeException(failWith!);
  }

  @override
  Future<void> load(Uint8List midi) async {
    calls.add('load');
    loaded = midi;
    tick = 0;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
    if (doneAfterPause) done = true;
  }

  /// While set, a stop waits for it (the real engine takes a moment to stop).
  Completer<void>? stopGate;

  @override
  Future<void> stop() async {
    if (stopGate case final gate?) await gate.future;
    calls.add('stop');
    playing = false;
    tick = 0;
    done = false;
  }

  @override
  Future<void> seek(int t) async {
    calls.add('seek $t');
    tick = t;
  }

  @override
  Future<void> setTempo(double factor) async => calls.add('tempo ${factor.toStringAsFixed(2)}');

  @override
  Future<void> setGain(double gain) async => calls.add('gain ${gain.toStringAsFixed(1)}');

  @override
  Future<KaraokeState> state() async => KaraokeState(playing: playing, done: done, tick: tick, totalTicks: total);

  @override
  Future<void> release() async => calls.add('release');
}

/// A song of 5 lines of two words each, a beat (480 ticks) a word.
/// Ten words, the first at tick [from].
MidiFile song([int from = 0]) => MidiFile.parse(smf(metas: [
      for (var i = 0; i < 10; i++) (from + i * 480, 5, '${i % 2 == 0 && i > 0 ? '/' : ''}w$i '),
    ]));

void main() {
  late FakeKaraokeEngine engine;
  late KaraokeSession s;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    engine = FakeKaraokeEngine();
    s = KaraokeSession(engine: engine, file: song(), pollEvery: const Duration(hours: 1));
  });
  tearDown(() => s.dispose());

  test('start makes the sounds ready, loads the song and plays it', () async {
    await s.start(SoundfontChoice.bundled);
    expect(engine.calls, ['prepare bundled', 'gain 2.0', 'load', 'play']);
    expect(s.loading, isFalse);
    expect(s.playing, isTrue);
    expect(s.error, isNull);
  });

  test('sounds that cannot be loaded give a plain message and nothing plays', () async {
    engine.failWith = 'That soundfont file is not there any more.';
    await s.start(SoundfontChoice.bundled);
    expect(s.error, contains('not there any more'));
    expect(engine.calls, ['prepare bundled']);
  });

  test('the volume is a multiplier of the synthesizer (louder than its own by default), kept for the next song', () async {
    await s.start(SoundfontChoice.bundled);
    engine.calls.clear();
    await s.setVolume(1);
    await s.setVolume(0.25);
    await s.setVolume(5);
    expect(engine.calls, ['gain 4.0', 'gain 1.0', 'gain 4.0']);
    expect(s.volume, 1.0);
    await s.setVolume(0.75);
    final next = KaraokeSession(engine: engine, file: song(), pollEvery: const Duration(hours: 1));
    engine.calls.clear();
    await next.start(SoundfontChoice.bundled);
    expect(next.volume, 0.75);
    expect(engine.calls, contains('gain 3.0'));
    next.dispose();
  });

  test('the line follows the ticks', () async {
    await s.start(SoundfontChoice.bundled);
    expect(s.file.lines.length, 5);
    engine.tick = 0;
    await s.refresh();
    expect(s.lineIndex, 0);
    engine.tick = 480;
    await s.refresh();
    engine.tick = 960 - 100;
    await s.refresh();
    expect(s.lineIndex, 1, reason: 'a line shows a beat before it is sung');
    engine.tick = 2000;
    await s.refresh();
    expect(s.lineIndex, 2);
  });

  test('play, pause, stop and seeking', () async {
    await s.start(SoundfontChoice.bundled);
    await s.togglePlay();
    expect(s.playing, isFalse);
    await s.togglePlay();
    expect(s.playing, isTrue);
    await s.seekTo(1000);
    expect(s.tick, 1000);
    expect(engine.calls.last, 'seek 1000');
    await s.skip(10);
    expect(s.tick, s.file.totalTicks.clamp(0, s.file.totalTicks), reason: 'kept within the song');
    await s.stop();
    expect(s.tick, 0);
    expect(s.playing, isFalse);
  });

  group('a part that plays over and over', () {
    test('is made of whole lines, and goes back to its start', () async {
      await s.start(SoundfontChoice.bundled);
      // The second line (words at 960 and 1440).
      engine.tick = 1000;
      await s.refresh();
      s.loopFromHere();
      expect(s.loopFrom, 480, reason: 'a beat before the line');
      expect(s.loopTo, isNull);
      engine.tick = 1500;
      await s.refresh();
      engine.calls.clear();
      s.loopToHere();
      expect(s.loopTo, 1920 - 240, reason: 'just before the next line');
      engine.tick = 1679;
      await s.refresh();
      expect(engine.calls, isEmpty);
      engine.tick = 1690;
      await s.refresh();
      expect(engine.calls, ['seek 480']);
      expect(s.tick, 480);
      // The player still says the old place for a moment: no second jump.
      engine.tick = 1700;
      await s.refresh();
      expect(engine.calls, ['seek 480']);
      expect(s.tick, 480);
      s.clearLoop();
      engine.tick = 1800;
      await s.refresh();
      expect(s.tick, 1800);
    });

    test('up to the end of the song: it starts again by itself', () async {
      await s.start(SoundfontChoice.bundled);
      engine.tick = 4000;
      await s.refresh();
      s
        ..loopFromHere()
        ..loopToHere();
      engine
        ..calls.clear()
        ..done = true
        ..playing = false;
      await s.refresh();
      expect(engine.calls, ['stop', 'play', 'seek ${s.loopFrom}']);
      expect((s.done, s.playing), (false, true));
    });

    test('an end with no start is from the start of the song; a start after the end drops the end', () async {
      await s.start(SoundfontChoice.bundled);
      engine.tick = 1000;
      await s.refresh();
      s.loopToHere();
      expect(s.loopFrom, 0);
      engine.tick = 3000;
      s.tick = 3000;
      s.loopFromHere();
      expect(s.loopTo, isNull);
    });
  });

  test('a song that has played to its end starts again from the beginning when play is pressed', () async {
    await s.start(SoundfontChoice.bundled);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await s.refresh();
    expect(s.done, isTrue);
    await s.togglePlay();
    expect(engine.calls.sublist(engine.calls.length - 2), ['stop', 'play']);
    expect(s.done, isFalse);
  });

  test('speed is kept between 0.5 and 2 and sent to the player', () async {
    await s.start(SoundfontChoice.bundled);
    await s.setTempo(3);
    expect(s.tempo, 2);
    await s.setTempo(0.1);
    expect(s.tempo, 0.5);
    expect(engine.calls.last, 'tempo 0.50');
  });

  test('changing the key loads the song again, shifted, and goes on from where it was', () async {
    await s.start(SoundfontChoice.bundled);
    await s.setTempo(1.5);
    engine.tick = 700;
    await s.refresh();
    engine.calls.clear();
    await s.setKey(3);
    expect(s.key, 3);
    expect(engine.calls, ['load', 'tempo 1.50', 'seek 700', 'play']);
    expect(engine.loaded, s.file.transposed(3));
    await s.setKey(99);
    expect(s.key, KaraokeSession.keyMost);
    await s.setKey(0);
    expect(engine.loaded, same(s.file.bytes), reason: 'key 0 is the file as it is');
  });

  test('pause then play carries on from the same place, though the synthesizer calls a paused song done', () async {
    engine.doneAfterPause = true;
    await s.start(SoundfontChoice.bundled);
    engine.tick = 1500;
    await s.refresh();
    expect(s.tick, 1500);
    await s.togglePlay();
    expect(s.playing, isFalse);
    engine.calls.clear();
    await s.refresh(); // the poll after the pause: the engine says "done", which is not believed
    expect(s.done, isFalse);
    expect(s.tick, 1500);
    await s.togglePlay();
    expect(engine.calls, ['play'], reason: 'no stop, no start over');
    expect(s.playing, isTrue);
    expect(s.tick, 1500);
  });

  test('a paused song stays paused when its key is changed', () async {
    await s.start(SoundfontChoice.bundled);
    await s.togglePlay();
    engine.calls.clear();
    await s.setKey(-2);
    expect(engine.calls.contains('play'), isFalse);
  });

  group('the screen', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> open(WidgetTester tester, {Size size = const Size(420, 800), Uint8List? bytes}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: '/songs/My_Song.mid',
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: bytes ?? song().bytes,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('shows the words, the controls, and plays at once', (tester) async {
      await open(tester);
      expect(engine.calls, containsAllInOrder(['prepare bundled', 'gain 2.0', 'load', 'play']));
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      for (final k in ['karaoke-play', 'karaoke-stop', 'karaoke-back', 'karaoke-forward', 'karaoke-position', 'karaoke-tempo', 'karaoke-key']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await tester.tap(find.byKey(const Key('karaoke-play')));
      await tester.pump();
      expect(engine.calls.last, 'pause');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the same controls in landscape', (tester) async {
      await open(tester, size: const Size(900, 420));
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      for (final k in ['karaoke-play', 'karaoke-tempo', 'karaoke-key', 'karaoke-position']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(tester.takeException(), isNull, reason: 'nothing overflows');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a file that is not MIDI says so', (tester) async {
      await open(tester, bytes: Uint8List.fromList([1, 2, 3, 4]));
      expect(find.byKey(const Key('karaoke-error')), findsOneWidget);
      expect(find.text('That is not a MIDI file.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a song with no words says that', (tester) async {
      await open(tester, bytes: smf());
      expect(find.byKey(const Key('karaoke-nowords')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
