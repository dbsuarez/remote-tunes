import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/features/cloud/cloud_config_store.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';
import 'package:remote_tunes/features/cloud/cloud_pickers.dart';
import 'package:remote_tunes/features/cloud/cloud_service.dart';
import 'package:remote_tunes/web/studio/browser_audio.dart';
import 'package:remote_tunes/web/studio/cloud_session.dart';
import 'package:remote_tunes/web/studio/cloud_studio.dart';
import 'package:remote_tunes/web/studio/panel_layout.dart';
import 'package:remote_tunes/web/web_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAudio implements BrowserAudio {
  final calls = <String>[];
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _done = StreamController<void>.broadcast();
  final _bad = StreamController<String>.broadcast();
  String? url;

  @override
  Future<void> setSource(String u) async {
    url = u;
    calls.add('source $u');
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration to) async => calls.add('seek ${to.inSeconds}');

  @override
  Future<void> setVolume(double v) async => calls.add('volume ${v.toStringAsFixed(2)}');

  @override
  Future<void> setSpeed(double speed) async => calls.add('speed $speed');

  @override
  Stream<Duration> get position => _pos.stream;
  @override
  Stream<Duration?> get duration => _dur.stream;
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<String> get problems => _bad.stream;

  void at(int seconds) => _pos.add(Duration(seconds: seconds));
  void length(int seconds) => _dur.add(Duration(seconds: seconds));
  void end() => _done.add(null);
  void fail(String m) => _bad.add(m);

  @override
  Future<void> dispose() async {}
}

const config = CloudConfig(publicUrl: 'https://cdn.example.com');

CloudSong s(String id, String title, String artist, String album, {int secs = 180, String? art}) =>
    CloudSong(id: id, title: title, artist: artist, album: album, durationSeconds: secs, audioKey: 'songs/$id.mp3', artKey: art);

CloudCatalog catalog() => CloudCatalog([
      s('a', 'Alpha', 'The Band', 'First'),
      s('b', 'Bravo', 'The Band', 'First'),
      s('c', 'Charlie', 'Solo Act', 'Other'),
      s('d', 'Delta', 'Solo Act', 'Other'),
    ], [
      const CloudPlaylist(id: 'p1', name: 'Mix', songIds: ['c', 'a']),
    ]);

void main() {
  late FakeAudio audio;
  late CloudPlayer player;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    audio = FakeAudio();
    player = CloudPlayer(
      config: config,
      catalog: catalog(),
      audio: audio,
      random: math.Random(1),
      client: MockClient((r) async {
        if (r.url.host == 'lrclib.net') {
          return http.Response(jsonEncode({'syncedLyrics': '[00:01.00] Hello', 'plainLyrics': 'Hello'}), 200);
        }
        return http.Response('', 404);
      }),
    );
  });
  tearDown(() => player.dispose());

  group('CloudPlayer', () {
    test('playing songs loads the first from its public link and plays; the state says what plays', () async {
      await player.source.playSongs([1, 2, 3], startSongId: 2);
      expect(audio.calls, ['source https://cdn.example.com/songs/b.mp3', 'volume 0.80', 'play']);
      final st = player.state;
      expect((st.title, st.artist, st.songId, st.queueLength, st.queueIndex), ('Bravo', 'The Band', 2, 3, 1));
      expect(st.isPlaying, isTrue);
      expect(st.source, 'cloud');
      audio.length(200);
      audio.at(7);
      await Future<void>.delayed(Duration.zero);
      expect((player.state.durationSeconds, player.state.positionSeconds), (200, 7));
    });

    test('next, previous, and the end of the queue with repeat off, queue and one', () async {
      await player.source.playSongs([1, 2, 3]);
      await player.next();
      expect(player.state.title, 'Bravo');
      await player.next();
      await player.next();
      expect(player.state.title, 'Charlie', reason: 'at the end, next does nothing with repeat off');
      audio.end();
      await Future<void>.delayed(Duration.zero);
      expect(player.state.isPlaying, isFalse, reason: 'the queue ended');
      await player.setRepeat(RepeatMode.queue);
      audio.end();
      await Future<void>.delayed(Duration.zero);
      expect(player.state.title, 'Alpha');
      await player.setRepeat(RepeatMode.one);
      audio.calls.clear();
      audio.end();
      await Future<void>.delayed(Duration.zero);
      expect(player.state.title, 'Alpha');
      expect(audio.calls.first, startsWith('source'), reason: 'the same song again');
      // Previous goes back, or to the start when the song is a few seconds in.
      await player.next();
      await player.setRepeat(RepeatMode.off);
      audio.at(10);
      await Future<void>.delayed(Duration.zero);
      audio.calls.clear();
      await player.previous();
      expect(audio.calls, ['seek 0']);
      audio.at(1);
      await Future<void>.delayed(Duration.zero);
      await player.previous();
      expect(player.state.title, 'Alpha');
    });

    test('shuffle keeps the song playing and mixes the rest; turning it off puts the list back', () async {
      await player.source.playSongs([1, 2, 3, 4]);
      await player.setShuffle(true);
      expect(player.state.title, 'Alpha');
      expect(player.queue.map((x) => x.id).toSet(), {'a', 'b', 'c', 'd'});
      expect(player.queue.first.id, 'a');
      await player.setShuffle(false);
      expect(player.queue.map((x) => x.id), ['a', 'b', 'c', 'd']);
      await player.setShuffle(true);
      await player.source.playSongs([4, 3, 2, 1], startSongId: 3);
      expect(player.state.title, 'Charlie');
      expect(player.queue.first.id, 'c', reason: 'it starts with the song chosen');
    });

    test('shuffle play with no song chosen starts with any song, not always the first', () async {
      await player.setShuffle(true);
      final firsts = <String>{};
      for (var i = 0; i < 40; i++) {
        await player.source.playSongs([1, 2, 3, 4]);
        firsts.add(player.queue.first.id);
        expect(player.queue.map((x) => x.id).toSet(), {'a', 'b', 'c', 'd'});
      }
      expect(firsts.length, greaterThan(1));
      await player.setShuffle(false);
      await player.source.playSongs([1, 2, 3, 4]);
      expect(player.queue.first.id, 'a', reason: 'without shuffle it is the first');
    });

    test('seek, volume, pause and play go to the sound', () async {
      await player.source.playSongs([1]);
      audio.calls.clear();
      await player.seek(42);
      await player.setVolume(1.5);
      await player.toggle();
      await player.toggle();
      expect(audio.calls, ['seek 42', 'volume 1.00', 'pause', 'play']);
      expect(player.state.volume, 1.0);
    });

    test('a song that cannot be played is said so', () async {
      await player.source.playSongs([1]);
      audio.fail('That song could not be played.');
      await Future<void>.delayed(Duration.zero);
      expect(player.problem, contains('could not be played'));
      expect(player.state.error, contains('could not be played'));
    });

    test('the library: songs by search, artist, album and playlist; playlists, artists, albums', () async {
      final src = player.source;
      expect((await src.songs(query: '', offset: 0, limit: 10)).total, 4);
      expect((await src.songs(query: 'alp', offset: 0, limit: 10)).items.map((e) => e.title), ['Alpha']);
      expect((await src.songs(artist: 'Solo Act', offset: 0, limit: 10)).items.map((e) => e.title).toSet(), {'Charlie', 'Delta'});
      expect((await src.songs(album: 'First', artist: 'The Band', offset: 0, limit: 10)).items.map((e) => e.title).toSet(), {'Alpha', 'Bravo'});
      final p = await src.songs(playlistId: 1, offset: 0, limit: 10);
      expect(p.items.map((e) => e.title), ['Charlie', 'Alpha'], reason: 'in the playlist\'s own order');
      expect(p.totalSeconds, 360);
      expect((await src.playlists(offset: 0, limit: 10)).items.single.name, 'Mix');
      expect((await src.artists(offset: 0, limit: 10)).items.map((e) => e.name).toSet(), {'The Band', 'Solo Act'});
      expect((await src.albums(offset: 0, limit: 10)).items.length, 2);
      expect((await src.songs(offset: 1, limit: 2)).items.length, 2);
    });

    test('the queue can be added to, read and played from', () async {
      await player.source.playSongs([1]);
      final before = player.state.queueRevision;
      await player.source.queueSongs([3]);
      expect(player.state.queueRevision, greaterThan(before), reason: 'a screen showing the queue reads it again');
      await player.source.queueSongs([4], playNext: true);
      final q = await player.source.loadQueue();
      expect(q.items.map((e) => e.song.title), ['Alpha', 'Delta', 'Charlie']);
      expect(q.currentIndex, 0);
      await player.source.playQueueItem(3);
      expect(player.state.title, 'Charlie');
    });

    test('lyrics come from LRCLIB and are kept', () async {
      final l = await player.lyrics(1);
      expect(l.found, isTrue);
      expect(l.synced, contains('Hello'));
      expect((await player.lyrics(1)).synced, l.synced);
    });

    test('a new catalog keeps what plays', () async {
      await player.source.playSongs([2, 3]);
      player.updateCatalog(CloudCatalog([s('x', 'New', 'Z', 'Z'), ...catalog().songs]));
      expect(player.state.title, 'Bravo');
      player.updateCatalog(CloudCatalog([s('x', 'New', 'Z', 'Z')]));
      expect(player.state.title, '');
    });
  });

  group('CloudStudio', () {
    Future<void> open(WidgetTester tester, {CloudConfig cfg = config, int status = 200, Size size = const Size(1300, 800)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var here = true;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => cfg),
          cloudServiceFactoryProvider.overrideWithValue((c) => CloudLibraryService(c, client: MockClient((r) async {
                if (r.url.path.endsWith('catalog.json')) return status == 200 ? http.Response(jsonEncode(catalog().toJson()), 200) : http.Response('', status);
                return http.Response('', 404);
              }))),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: StatefulBuilder(
            builder: (context, setState) => CloudStudio(
              audio: () => audio,
              modeSwitch: StudioModeSwitch(here: here, onChanged: (v) => setState(() => here = v)),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> done(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('it reads the catalog from the public address and shows the studio, with the switch', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await open(tester);
      expect(find.byKey(const Key('panel-left')), findsOneWidget);
      expect(find.byKey(const Key('studio-mode')), findsOneWidget);
      expect(find.byKey(const ValueKey('lib-playlist-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('song-1')), findsOneWidget);
      expect(find.text('Play here'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('song-2')));
      await tester.pump();
      await tester.pump();
      expect(audio.url, 'https://cdn.example.com/songs/b.mp3');
      expect(find.byKey(const Key('bar-title')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('bar-title'))).data, 'Bravo');
      await done(tester);
    });

    testWidgets('the Upload button is only there where the browser can pick songs, and without keys it says what to set up first', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('cloud-studio-upload')), findsNothing, reason: 'this browser cannot pick files');
      await done(tester);
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var picked = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => config),
          cloudSongPickerProvider.overrideWithValue(() async {
            picked++;
            return const [];
          }),
          cloudServiceFactoryProvider.overrideWithValue((c) => CloudLibraryService(c, client: MockClient((r) async => r.url.path.endsWith('catalog.json') ? http.Response(jsonEncode(catalog().toJson()), 200) : http.Response('', 404)))),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: () => audio, modeSwitch: const SizedBox())),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('cloud-studio-upload')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cloud-studio-upload')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Set up uploading first'), findsOneWidget, reason: 'the public address alone cannot upload: the keys are needed');
      expect(picked, 0);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await done(tester);
    });

    testWidgets('with no public address it says what to do', (tester) async {
      await open(tester, cfg: const CloudConfig());
      expect(find.byKey(const Key('cloud-studio-setup')), findsOneWidget);
      expect(find.byKey(const Key('studio-mode')), findsOneWidget, reason: 'the way back is still there');
      expect(find.byKey(const Key('panel-left')), findsNothing);
      await done(tester);
    });

    testWidgets('a library that cannot be read says so and can be tried again', (tester) async {
      await open(tester, status: 500);
      expect(find.byKey(const Key('cloud-studio-retry')), findsOneWidget);
      expect(find.byKey(const Key('cloud-studio-message')), findsOneWidget);
      await done(tester);
    });

    test('the page opens on its own player unless the owner chose to control the phone', () async {
      SharedPreferences.setMockInitialValues({});
      expect(WebStorage(await SharedPreferences.getInstance()).playHere, isTrue);
      SharedPreferences.setMockInitialValues({'rt.web.play_here': false});
      expect(WebStorage(await SharedPreferences.getInstance()).playHere, isFalse);
    });

    test('panel sizes are only what the studio needs', () {
      expect(StudioSizes().rightOpen, isTrue);
    });
  });
}
