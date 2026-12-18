import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/tv/tv_sound.dart';
import 'package:remote_tunes/features/tv/tv_sound_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tvSound.value = TvSound.before;
  });

  test('a TV that never changed its sound plays the suggested values (they stopped the Mi Box crackle)', () async {
    expect(tvSoundFirst, TvSound.suggested);
    tvSound.value = tvSoundFirst;
    await loadTvSound();
    expect(tvSound.value, TvSound.suggested, reason: 'nothing saved: it stays');
  });

  group('the settings', () {
    test('as before is how 1.0.156 played (Auto); the suggested values are the safer ones', () {
      expect(TvSound.before.toJson(), {'buffer': 0, 'ahead': 4, 'notes': 64, 'rate': 44100, 'path': 'fast'});
      expect(TvSound.suggested.toJson(), {'buffer': 1024, 'ahead': 4, 'notes': 48, 'rate': 48000, 'path': 'steady'});
      // Auto: FluidSynth's own oboe driver, as before (OpenSL ES would make 1024 at a time).
      expect(TvSound.before.synth, (sampleRate: 44100, bufferSize: 1024, polyphony: 64, periods: 4, path: 0));
      expect(TvSound.before.lagMs, 0);
      // A size: our own AAudio stream, its buffer 1024 x 4 = 85 ms at 48000.
      expect(TvSound.suggested.synth, (sampleRate: 48000, bufferSize: 1024, polyphony: 48, periods: 4, path: 5));
      expect(TvSound.suggested.lagMs, 85);
    });

    test('each path and size go the right way, and the delay is the one that is really there', () {
      TvSound with_(String path, int buffer, [int ahead = 4]) =>
          TvSound.before.withValue('path', path)!.withValue('buffer', buffer)!.withValue('ahead', ahead)!;
      expect([for (final p in ['fast', 'steady', 'saving', 'old']) with_(p, 0).synth.path], [0, 1, 2, 3]);
      expect([for (final p in ['fast', 'steady', 'saving', 'old']) with_(p, 2048).synth.path], [4, 5, 6, 3]);
      expect(with_('saving', 2048, 8).lagMs, 372); // 2048 x 8 at 44100
      // Old always keeps 2 of them, whatever Buffers ahead says; Auto with Old makes 1024.
      expect(with_('old', 2048, 8).lagMs, 93);
      expect(with_('old', 0).lagMs, 46);
      expect(with_('old', 2048).uses('ahead'), isFalse);
      expect(with_('fast', 0).uses('ahead'), isFalse);
      expect(with_('fast', 512).uses('ahead'), isTrue);
      expect(with_('fast', 0).uses('buffer'), isTrue);
    });

    test('only a choice can be set; a broken save stays as before', () {
      expect(TvSound.before.withValue('buffer', 4096)!.buffer, 4096);
      expect(TvSound.before.withValue('path', 'old')!.path, TvSoundPath.old);
      expect(TvSound.before.withValue('buffer', 777), isNull);
      expect(TvSound.before.withValue('nope', 1), isNull);
      expect(TvSound.fromJson({'buffer': 999, 'ahead': 8, 'path': 'zzz'}), TvSound.before.withValue('ahead', 8));
      expect(TvSound.fromJson('junk'), TvSound.before);
      expect(TvSound.fromJson(TvSound.suggested.toJson()), TvSound.suggested);
    });

    test('kept on the TV and read back', () async {
      await setTvSound(TvSound.suggested);
      final saved = (await SharedPreferences.getInstance()).getString('tv_sound')!;
      expect(jsonDecode(saved), TvSound.suggested.toJson());
      tvSound.value = TvSound.before;
      await loadTvSound();
      expect(tvSound.value, TvSound.suggested);
    });

    test('the control sets one, all suggested, all as before, and says no to a wrong one', () async {
      var tried = 0;
      final c = TvSoundControl(tryIt: () async => ++tried == 1 ? null : 'busy', stopTry: () async {}, trying: () => tried > 0);
      expect(await c.set('notes', 32), isNull);
      expect(tvSound.value.notes, 32);
      expect(await c.set('notes', 33), 'That cannot be chosen.');
      expect(await c.set('suggested', true), isNull);
      expect(tvSound.value, TvSound.suggested);
      expect(await c.set('before', true), isNull);
      expect(tvSound.value, TvSound.before);
      expect(await c.set('try', true), isNull);
      expect(await c.set('try', true), 'busy');
      final st = c.state();
      expect(st['trying'], isTrue);
      expect((st['items']! as List).map((i) => (i as Map)['name']), ['buffer', 'ahead', 'notes', 'rate', 'path']);
      expect((st['items']! as List).every((i) => ((i as Map)['help'] as String).contains('Suggested')), isTrue);
    });
  });

  test('the busy passage is a real song with piano, strings, bass, brass and drums, about 12 seconds', () {
    final f = MidiFile.parse(busyTestSong());
    expect(f.totalSeconds, inInclusiveRange(11.0, 13.5));
    expect(f.instruments.length, greaterThanOrEqualTo(4));
  });

  group('the TV\'s player', () {
    late FakeKaraokeEngine engine;
    late ValueNotifier<TvSound> sound;
    late TvDisplayServer server;
    late int port;
    TvKaraokeEngine? phone;

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 100 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(ok(), isTrue);
    }

    setUp(() async {
      engine = FakeKaraokeEngine()..tick = 0;
      sound = ValueNotifier(TvSound.before);
      server = TvDisplayServer(
        engine: engine,
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        name: 'Living room',
        newPin: () => '1234',
        pollEvery: const Duration(milliseconds: 20),
        sound: sound,
      );
      port = await server.start(port: 0);
    });

    tearDown(() async {
      await phone?.release();
      phone = null;
      await server.stop();
    });

    test('a change with no song on starts the synthesizer again at once', () async {
      sound.value = TvSound.suggested;
      await until(() => engine.calls.contains('release') && engine.calls.last.startsWith('prepare'));
    });

    test('with a song on, the change waits for the next song', () async {
      phone = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
      await phone!.load(song().bytes);
      await phone!.play();
      await until(() => server.display.playing);
      engine.calls.clear();
      sound.value = TvSound.suggested;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(engine.calls, isNot(contains('release')));
      expect(await server.trySound(), 'A song is on. Try it after this song.');
      await phone!.load(song().bytes);
      expect(engine.calls.indexOf('release'), lessThan(engine.calls.indexOf('load')));
    });

    test('Try it plays the busy passage at once, and Stop stops it', () async {
      expect(await server.trySound(), isNull);
      expect(server.trying, isTrue);
      expect(engine.loaded, busyTestSong());
      expect(engine.calls, containsAllInOrder(['load', 'play']));
      // Changed while it plays: on again with the new sound.
      engine.calls.clear();
      sound.value = TvSound.suggested;
      await until(() => engine.calls.contains('release') && engine.calls.last == 'play');
      await server.stopTry();
      expect(server.trying, isFalse);
      expect(engine.playing, isFalse);
    });

    test('the words wait as long as the bigger room delays the music', () async {
      sound.value = TvSound.suggested;
      phone = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
      await phone!.load(song().bytes);
      await phone!.play();
      final file = server.display.file!;
      engine.tick = 4 * 480;
      final at = (file.secondsAt(engine.tick) * 1000).round();
      await until(() => server.display.tick == engine.tick);
      expect(server.display.position.value, at - TvSound.suggested.lagMs);
    });
  });

  testWidgets('the TV\'s dialog: OK steps on, Left steps back, the help follows the focus, Suggested sets them all', (tester) async {
    var tried = 0;
    final c = TvSoundControl(tryIt: () async {
      tried++;
      return null;
    }, stopTry: () async {}, trying: () => false);
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Builder(builder: (context) {
      return Scaffold(body: Center(child: TextButton(onPressed: () => showTvSoundSettings(context, c), child: const Text('open'))));
    })));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('‹  Auto  ›'), findsOneWidget);
    expect(find.textContaining('Suggested: 1024'), findsOneWidget);
    // With Auto, Buffers ahead does nothing, and says so; the words do not wait.
    expect(find.text('  not used'), findsOneWidget);
    expect(find.text('Auto: Android picks how much is kept ready; the words do not wait.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tvSound.value.buffer, 512);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(tvSound.value.buffer, 256);
    expect(find.text('  not used'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.textContaining('Suggested: 4; still crackling: 8'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tvs-suggested')));
    await tester.pumpAndSettle();
    expect(tvSound.value, TvSound.suggested);
    expect(find.text('‹  Steady  ›'), findsOneWidget);
    expect(find.text('The music now comes about 85 ms after it is made; the words wait for it.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tvs-try')));
    await tester.pumpAndSettle();
    expect(tried, 1);
    expect(find.byKey(const Key('tvs-said')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tvs-before')));
    await tester.pumpAndSettle();
    expect(tvSound.value, TvSound.before);
  });
}
