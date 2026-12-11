import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/core/session/playback_session.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart' show backdropFilePickerProvider;
import 'package:remote_tunes/features/music/landscape_player.dart';
import 'package:remote_tunes/features/music/music_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source implements MusicSource {
  final played = <int>[];

  @override
  Future<QueueSnapshot> loadQueue() async => QueueSnapshot(items: [
        RemoteQueueItem(queueItemId: 1, song: RemoteSong.fromJson({'id': 1, 'title': 'First', 'artist': 'A'}), isCurrent: true),
        RemoteQueueItem(queueItemId: 2, song: RemoteSong.fromJson({'id': 2, 'title': 'Second', 'artist': 'B'}), isCurrent: false),
      ]);

  @override
  Future<Uint8List?> artFor(int songId, {int size = 96}) async => null;

  @override
  Future<void> playQueueItem(int id) async => played.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements PlaybackSession {
  _Session(this.state, {this.lyricsAre = const RemoteLyrics()});

  @override
  PlaybackState state;
  RemoteLyrics lyricsAre;
  final calls = <String>[];
  @override
  final _Source source = _Source();

  @override
  bool get enabled => true;
  @override
  bool get isRemote => false;
  @override
  Future<void> toggle() async => calls.add('toggle');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> seek(int seconds) async => calls.add('seek $seconds');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume');
  @override
  Future<void> setSpeed(double speed) async => calls.add('speed');
  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');
  @override
  Future<void> setRepeat(RepeatMode mode) async => calls.add('repeat ${mode.name}');
  @override
  Future<void> setSleepTimer(int minutes, {bool finishSong = false}) async {}
  @override
  Future<void> setFavorite(int songId, bool favorite) async => calls.add('favorite $favorite');
  @override
  Future<RemoteLyrics> lyrics(int songId) async => lyricsAre;
  @override
  Widget art(int? songId, {required double size, double? radius}) => SizedBox(key: const Key('the-art'), width: size, height: size);
}

PlaybackState playing({int position = 5}) => PlaybackState(
      title: 'Blue Song',
      artist: 'The Band',
      songId: 7,
      isPlaying: true,
      positionSeconds: position,
      durationSeconds: 200,
      queueLength: 2,
    );

void main() {
  group('TiltWatcher', () {
    test('what one reading says', () {
      expect(TiltWatcher.classify(9.5, 0.5, 1), isTrue, reason: 'on its side');
      expect(TiltWatcher.classify(-9.5, 0.5, 1), isTrue, reason: 'the other side');
      expect(TiltWatcher.classify(0.3, 9.7, 1), isFalse, reason: 'upright');
      expect(TiltWatcher.classify(0.2, 0.3, 9.8), isNull, reason: 'flat on a table');
      expect(TiltWatcher.classify(5, 5, 5), isNull, reason: 'in between');
    });

    test('a turn is told once it has lasted, not for a shake, and each change once', () async {
      final c = StreamController<(double, double, double)>();
      final told = <bool>[];
      final w = TiltWatcher(samples: c.stream, hold: const Duration(milliseconds: 80), onChange: told.add)..start();
      Future<void> feed(double x, double y, double z, int times) async {
        for (var i = 0; i < times; i++) {
          c.add((x, y, z));
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      }

      await feed(9, 0.5, 1, 1); // a flick
      await feed(0, 9.8, 1, 1);
      expect(told, isEmpty);
      await feed(9, 0.5, 1, 6); // held on its side
      expect(told, [true]);
      await feed(9, 0.5, 1, 6); // still: nothing new
      expect(told, [true]);
      await feed(0, 0, 9.8, 6); // laid flat: nothing
      expect(told, [true]);
      await feed(0.2, 9.7, 1, 6); // stood up
      expect(told, [true, false]);
      w.stop();
      await c.close();
    });
  });

  group('LandscapePlayer', () {
    setUp(() => SharedPreferences.setMockInitialValues({'lyric_stage_backdrop': '{"k":"plain","d":0.45}'}));

    late _Session session;
    late ValueNotifier<PlaybackSession> live;
    var closed = 0;

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      closed = 0;
      live = ValueNotifier(session);
      await tester.pumpWidget(MaterialApp(home: LandscapePlayer(live: live, onClose: () => closed++)));
      await tester.pump();
    }

    testWidgets('the cover is on the left and the title and controls on the right', (tester) async {
      session = _Session(playing());
      await open(tester);
      expect(find.byKey(const Key('land-cover')), findsOneWidget);
      expect(find.byKey(const Key('the-art')), findsOneWidget);
      expect(find.text('Blue Song'), findsOneWidget);
      expect(find.text('The Band'), findsOneWidget);
      final cover = tester.getCenter(find.byKey(const Key('land-cover'))).dx;
      final title = tester.getCenter(find.byKey(const Key('land-title'))).dx;
      expect(cover, lessThan(450));
      expect(title, greaterThan(450));
      await tester.tap(find.byIcon(Icons.shuffle_rounded));
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded).first);
      expect(session.calls, containsAll(['shuffle true', 'toggle', 'next']));
      await tester.tap(find.byKey(const Key('land-close')));
      expect(closed, 1);
    });

    testWidgets('the lyrics replace the cover, follow the song, and can fill the screen', (tester) async {
      session = _Session(playing(position: 2), lyricsAre: const RemoteLyrics(found: true, synced: '[00:00.00] First words\n[00:10.00] Later words\n[00:20.00] Last words'));
      await open(tester);
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('land-cover')), findsNothing);
      expect(find.byKey(const Key('land-lyrics')), findsOneWidget);
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      expect(find.byKey(const Key('land-title')), findsOneWidget, reason: 'the controls are still there');
      // The bar on the lyrics: bigger, not closed.
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the song plays on: the words do not settle before the bar hides
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('land-title')), findsNothing, reason: 'the whole screen is the words');
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      expect(find.byKey(const Key('land-stage-play')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-songs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stage-queue-2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stage-queue-2')));
      await tester.pumpAndSettle();
      expect(session.source.played, [2]);
      // Back to the half screen, then to the cover.
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('land-title')), findsOneWidget);
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('land-cover')), findsOneWidget);
    });

    testWidgets('the background window of the lyrics offers a picture or a video where the app has a file browser', (tester) async {
      session = _Session(playing(position: 2), lyricsAre: const RemoteLyrics(found: true, synced: '[00:00.00] First words'));
      tester.view.physicalSize = const Size(900, 420);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      live = ValueNotifier(session);
      await tester.pumpWidget(ProviderScope(
        overrides: [backdropFilePickerProvider.overrideWithValue((context, ext, title) async => null)],
        child: MaterialApp(home: LandscapePlayer(live: live, onClose: () {})),
      ));
      await tester.pump();
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the song plays on: the words do not settle before the bar hides
      await tester.tap(find.byKey(const Key('stage-backdrop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bd-picture')), findsOneWidget);
      expect(find.byKey(const Key('bd-video')), findsOneWidget);
    });

    testWidgets('words with no times are spread over the song and it says so; none found says that', (tester) async {
      session = _Session(playing(), lyricsAre: const RemoteLyrics(found: true, plain: 'one\ntwo\nthree'));
      await open(tester);
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('land-untimed')), findsOneWidget);
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pump();
      session.lyricsAre = const RemoteLyrics();
      session = _Session(playing(), lyricsAre: const RemoteLyrics());
      live.value = session;
      await tester.tap(find.byKey(const Key('land-lyrics-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('stage-empty')), findsOneWidget);
    });
  });
}
