import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/karaoke_practice.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

class FakeRecorder implements SingRecorder {
  bool allow = true;
  bool fail = false;
  final calls = <String>[];

  @override
  Future<bool> allowed() async => allow;
  @override
  Future<void> start(String path) async {
    if (fail) throw StateError('no microphone');
    calls.add('start ${path.split('/').last}');
  }

  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> dispose() async => calls.add('dispose');
}

class FakePlayer implements RecordingPlayer {
  final calls = <String>[];
  Completer<void>? _now;

  @override
  Future<void> play(String path) {
    calls.add('play ${path.split(RegExp(r'[\\/]')).last}');
    return (_now = Completer<void>()).future;
  }

  void end() => _now!.complete();

  @override
  Future<void> stop() async {
    calls.add('stop');
    if (!(_now?.isCompleted ?? true)) _now!.complete();
  }

  @override
  Future<void> dispose() async => calls.add('dispose');
}

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('practice');
    recordingsFolder = '${dir.path}/Recordings';
  });
  tearDown(() {
    recordingsFolder = defaultRecordingsFolder;
    dir.deleteSync(recursive: true);
  });

  test('the name of a recording is one a phone can keep', () {
    final t = DateTime(2026, 12, 1, 9, 5, 3);
    expect(recordingName('AC/DC: "Who?"  Made', t), 'AC DC Who Made 2026-12-01 09.05.03');
    expect(recordingName('', t), 'Song 2026-12-01 09.05.03');
    expect(recordingName('x' * 200, t).length, 80 + 20);
  });

  test('recording: what stops it from starting is said; it ends once; leaving the song ends it', () async {
    final mic = FakeRecorder()..allow = false;
    final r = PracticeRecording(recorder: mic);
    expect(await r.start('Imagine'), contains('microphone'));
    expect(r.on, isFalse);
    mic
      ..allow = true
      ..fail = true;
    expect(await r.start('Imagine'), contains('could not start'));
    expect(r.on, isFalse);
    mic.fail = false;
    expect(await r.start('Imagine'), isNull);
    expect(r.on, isTrue);
    expect(mic.calls.single, startsWith('start Imagine 20'));
    expect(await r.stop(), contains('Recordings/Imagine'));
    expect(await r.stop(), isNull);
    expect(mic.calls.where((c) => c == 'stop').length, 1);
    await r.start('Imagine');
    r.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(mic.calls.sublist(mic.calls.length - 2), ['stop', 'dispose']);
  });

  Future<void> openSong(WidgetTester tester, FakeKaraokeEngine engine, FakeRecorder mic) async {
    await tester.pumpWidget(MaterialApp(
      home: KaraokePlayerScreen(path: '/songs/My_Song.mid', engine: engine, store: SoundfontStore(folder: () async => throw UnimplementedError()), bytes: song().bytes, recorder: mic),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  for (final (name, size) in [('upright', const Size(400, 800)), ('sideways', const Size(800, 380)), ('narrow', const Size(320, 640))]) {
    testWidgets('the Practice button brings the buttons; a part is chosen and cleared ($name)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final engine = FakeKaraokeEngine();
      await openSong(tester, engine, FakeRecorder());
      expect(find.byKey(const Key('practice-row')), findsNothing);
      await tester.tap(find.byKey(const Key('karaoke-practice')));
      await tester.pump();
      expect(find.byKey(const Key('practice-row')), findsOneWidget);
      expect(find.byKey(const Key('practice-clear')), findsNothing);
      engine.tick = 2000;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('practice-to')));
      await tester.pump();
      expect(find.textContaining('From 0:00'), findsOneWidget);
      expect(find.byKey(const Key('practice-clear')), findsOneWidget);
      engine.tick = 4500;
      await tester.pump(const Duration(milliseconds: 200));
      expect(engine.calls.last, 'seek 0');
      await tester.ensureVisible(find.byKey(const Key('practice-clear')));
      await tester.tap(find.byKey(const Key('practice-clear')));
      await tester.pump();
      expect(find.text('From here'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('Record starts a paused song, and the end of the song ends the recording', (tester) async {
    final engine = FakeKaraokeEngine(), mic = FakeRecorder();
    await openSong(tester, engine, mic);
    await tester.tap(find.byKey(const Key('karaoke-play')));
    await tester.pump();
    expect(engine.playing, isFalse);
    await tester.tap(find.byKey(const Key('karaoke-practice')));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('practice-record')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(mic.calls.single, startsWith('start My Song 20'));
    expect(engine.playing, isTrue);
    expect(find.textContaining('Stop'), findsOneWidget);
    engine
      ..playing = false
      ..done = true;
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(mic.calls.last, 'stop');
    expect(find.text('The recording is kept.'), findsOneWidget);
    // It goes away by itself (it would cover the words).
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('The recording is kept.'), findsNothing);
    await close(tester);
  });

  testWidgets('the recordings: played, stopped and deleted', (tester) async {
    Directory(recordingsFolder).createSync();
    File('$recordingsFolder/Old 1.m4a')
      ..writeAsBytesSync([1])
      ..setLastModifiedSync(DateTime(2026, 1, 1));
    File('$recordingsFolder/New 2.m4a').writeAsBytesSync([1, 2]);
    File('$recordingsFolder/notes.txt').writeAsBytesSync([1]);
    final player = FakePlayer();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RecordingsSheet(player: player))));
    expect(find.text('New 2'), findsOneWidget);
    expect(tester.getTopLeft(find.text('New 2')).dy, lessThan(tester.getTopLeft(find.text('Old 1')).dy));
    expect(find.text('notes'), findsNothing);
    await tester.tap(find.text('New 2'));
    await tester.pump();
    expect(find.byIcon(Icons.stop_circle_rounded), findsOneWidget);
    player.end();
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.stop_circle_rounded), findsNothing);
    await tester.tap(find.text('Old 1'));
    await tester.pump();
    await tester.tap(find.text('Old 1'));
    await tester.pump();
    await tester.pump();
    expect(player.calls, ['play New 2.m4a', 'play Old 1.m4a', 'stop']);
    expect(find.byIcon(Icons.stop_circle_rounded), findsNothing);
    await tester.tap(find.byKey(const Key('recording-delete-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recording-delete-yes')));
    await tester.pumpAndSettle();
    expect(find.text('Old 1'), findsNothing);
    expect(File('$recordingsFolder/Old 1.m4a').existsSync(), isFalse);
    expect(File('$recordingsFolder/New 2.m4a').existsSync(), isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(player.calls.last, 'dispose');
  });
}
