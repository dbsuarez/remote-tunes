import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/features/music/landscape_player.dart';
import 'package:remote_tunes/features/youtube/youtube_player.dart';
import 'package:remote_tunes/features/youtube/youtube_screen.dart';
import 'package:remote_tunes/features/youtube/youtube_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player implements YtPlayer {
  final calls = <String>[];
  final said = StreamController<YtEvent>.broadcast();

  @override
  Widget get view => const ColoredBox(key: Key('yt-view'), color: Colors.black);
  @override
  Stream<YtEvent> get events => said.stream;
  @override
  Future<void> load(YtRequest r) async => calls.add('load ${r.videos.join(',')} ${r.playlist ?? ''} @${r.start}');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> playAt(int index) async => calls.add('playAt $index');
  @override
  Future<void> seek(int seconds) async => calls.add('seek $seconds');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume $volume');
  @override
  Future<void> setSpeed(double speed) async => calls.add('speed $speed');
  @override
  Future<void> setRepeat(RepeatMode mode) async => calls.add('repeat ${mode.name}');
  @override
  void dispose() {}
}

void main() {
  group('what was typed', () {
    test('a video, a short link, a playlist link and a video inside a playlist', () {
      expect(YtRequest.fromLink('https://www.youtube.com/watch?v=WRmBChQjZPs')!.videos, ['WRmBChQjZPs']);
      expect(YtRequest.fromLink('youtu.be/WRmBChQjZPs?si=x')!.videos, ['WRmBChQjZPs']);
      expect(YtRequest.fromLink('https://m.youtube.com/shorts/WRmBChQjZPs')!.videos, ['WRmBChQjZPs']);
      expect(YtRequest.fromLink('https://music.youtube.com/playlist?list=PL123abc_-456')!.playlist, 'PL123abc_-456');
      final both = YtRequest.fromLink('https://www.youtube.com/watch?v=WRmBChQjZPs&list=PL123abc')!;
      expect(both.playlist, 'PL123abc');
    });

    test('words and other sites are not links', () {
      expect(YtRequest.fromLink('matisyahu one day'), isNull);
      expect(YtRequest.fromLink('https://example.com/watch?v=WRmBChQjZPs'), isNull);
    });
  });

  group('searching', () {
    test('videos and playlists, with the names as written', () async {
      late Uri asked;
      final search = YouTubeSearch('KEY', client: MockClient((r) async {
        asked = r.url;
        return http.Response(
            jsonEncode({
              'items': [
                {'id': {'videoId': 'abc'}, 'snippet': {'title': 'Don&#39;t &amp; Do', 'channelTitle': 'Band'}},
                {'id': {'playlistId': 'PL9'}, 'snippet': {'title': 'Mix', 'channelTitle': 'Someone'}},
              ]
            }),
            200);
      }));
      final found = await search.find('one day', playlists: false);
      expect(asked.queryParameters['type'], 'video');
      expect(asked.queryParameters['videoEmbeddable'], 'true');
      expect(asked.queryParameters['key'], 'KEY');
      expect(found.first.title, "Don't & Do");
      expect(found.first.videoId, 'abc');
      expect(found.last.playlistId, 'PL9');
      await search.find('mix', playlists: true);
      expect(asked.queryParameters['type'], 'playlist');
      expect(asked.queryParameters.containsKey('videoEmbeddable'), isFalse);
    });

    test('a refusal is said in plain words', () async {
      final search = YouTubeSearch('KEY', client: MockClient((r) async => http.Response(jsonEncode({'error': {'errors': [{'reason': 'quotaExceeded'}]}}), 403)));
      await expectLater(search.find('x', playlists: false), throwsA(isA<YtProblem>().having((e) => e.message, 'message', contains('today'))));
    });
  });

  group('the screen', () {
    late _Player player;
    final screen = <String>[];
    var stopped = 0;
    String? carried;
    http.Client? client;
    Uint8List? saved;
    Uint8List? chosen;

    late StreamController<(double, double, double)> tilt;

    setUp(() {
      tilt = StreamController<(double, double, double)>.broadcast();
      TiltWatcher.sensor = () => tilt.stream;
      SharedPreferences.setMockInitialValues({});
      player = _Player();
      screen.clear();
      stopped = 0;
      carried = null;
      client = null;
      saved = null;
      chosen = null;
    });

    Future<void> open(WidgetTester tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/screen'), (c) async {
        screen.add('${c.method} ${c.arguments}');
        return null;
      });
      await tester.pumpWidget(MaterialApp(home: YouTubeScreen(player: () => player, beforePlaying: () async => stopped++, bundled: () async => carried, client: client, saveFile: (name, bytes) async {
        saved = bytes;
        return true;
      }, openFile: () async => chosen)));
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key('yt-input')), text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    testWidgets('a pasted link plays, after stopping the app\'s own music', (tester) async {
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      expect(player.calls, ['load WRmBChQjZPs  @0']);
      expect(stopped, 1);
    });

    String lists() => jsonEncode({
          'lists': [
            {'name': 'Mine', 'playlist': 'PL1', 'videos': ['aaaaaaaaaaa', 'bbbbbbbbbbb']},
            {'name': 'World', 'videos': ['ccccccccccc']},
          ]
        });

    testWidgets('a saved list plays on opening, and the one chosen last is the one opened next time, even when the build no longer carries it', (tester) async {
      carried = lists();
      await open(tester);
      expect(player.calls, ['load aaaaaaaaaaa,bbbbbbbbbbb  @0']);
      await tester.tap(find.byKey(const Key('yt-browse')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('World'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'load ccccccccccc  @0');

      await tester.pumpWidget(const SizedBox());
      carried = null;
      player = _Player();
      await open(tester);
      expect(player.calls, ['load ccccccccccc  @0']);
    });

    testWidgets('the button on the player opens the saved lists', (tester) async {
      carried = lists();
      await open(tester);
      await tester.tap(find.byKey(const Key('yt-lists')));
      await tester.pumpAndSettle();
      expect(find.text('2 songs'), findsOneWidget);
      await tester.tap(find.text('World'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'load ccccccccccc  @0');
      expect(find.descendant(of: find.byKey(const Key('yt-lists')), matching: find.text('World')), findsOneWidget);
    });

    Future<void> menu(WidgetTester tester, String item) async {
      await tester.tap(find.byKey(const Key('yt-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('lists are exported with the names known, and imported on another phone', (tester) async {
      SharedPreferences.setMockInitialValues({'rt.youtube.titles': jsonEncode({'aaaaaaaaaaa': ['A name', 'A band'], 'zzzzzzzzzzz': ['Not in a list', '']})});
      carried = lists();
      await open(tester);
      await menu(tester, 'Export lists');
      final file = jsonDecode(utf8.decode(saved!)) as Map;
      expect([for (final l in file['lists'] as List) l['name']], ['Mine', 'World']);
      expect((file['titles'] as Map).keys, ['aaaaaaaaaaa']);

      // The other phone: nothing of its own.
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({});
      carried = null;
      player = _Player();
      chosen = saved;
      await open(tester);
      await menu(tester, 'Import lists');
      expect(find.text('2 lists imported.'), findsOneWidget);
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('World'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString('rt.youtube.titles'), contains('A name'));
    });

    testWidgets('another kind of file is turned down', (tester) async {
      chosen = utf8.encode('hello');
      await open(tester);
      await menu(tester, 'Import lists');
      expect(find.text('That is not a file of YouTube lists.'), findsOneWidget);
    });

    testWidgets('a pasted link is remembered and opened next time', (tester) async {
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      await tester.pumpWidget(const SizedBox());
      player = _Player();
      await open(tester);
      expect(player.calls, ['load WRmBChQjZPs  @0']);
    });

    testWidgets('the link of a saved playlist plays its saved videos, not the playlist', (tester) async {
      carried = lists();
      await open(tester);
      player.calls.clear();
      await tester.tap(find.byKey(const Key('yt-browse')));
      await tester.pumpAndSettle();
      await type(tester, 'https://www.youtube.com/playlist?list=PL1');
      expect(player.calls, ['load aaaaaaaaaaa,bbbbbbbbbbb  @0']);
    });

    testWidgets('with a key, a playlist is read from YouTube, page after page', (tester) async {
      SharedPreferences.setMockInitialValues({'rt.youtube.key': 'KEY'});
      client = MockClient((r) async {
        final second = r.url.queryParameters['pageToken'] == 'two';
        return http.Response(
            jsonEncode({
              'items': [
                {'contentDetails': {'videoId': second ? 'eeeeeeeeeee' : 'ddddddddddd'}},
              ],
              if (!second) 'nextPageToken': 'two',
            }),
            200);
      });
      await open(tester);
      await type(tester, 'https://www.youtube.com/playlist?list=PL2');
      expect(player.calls, ['load ddddddddddd,eeeeeeeeeee  @0']);
    });

    testWidgets('without a key or a saved copy, YouTube is asked for the playlist itself', (tester) async {
      await open(tester);
      await type(tester, 'https://www.youtube.com/playlist?list=PL3');
      expect(player.calls, ['load  PL3 @0']);
      expect(ytProblemFor(2, asPlaylist: true), contains('would not load this playlist'));
      expect(ytProblemFor(150, asPlaylist: false), contains('does not let other apps'));
    });

    testWidgets('the app\'s own Now Playing shows the video, and its buttons and queue drive YouTube', (tester) async {
      client = MockClient((r) async => r.url.path == '/oembed'
          ? http.Response(jsonEncode({'title': 'Named ${r.url.queryParameters['url']!.split('=').last}', 'author_name': 'A band'}), 200)
          : http.Response('', 404));
      carried = lists();
      await open(tester);
      player.said.add(const YtEvent(
          videoId: 'aaaaaaaaaaa', title: 'First song', author: 'Singer', position: 12, duration: 200, isPlaying: true, index: 0, videos: ['aaaaaaaaaaa', 'bbbbbbbbbbb']));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('yt-view')), findsOneWidget);
      expect(find.text('First song'), findsWidgets);
      expect(find.text('Track 1 of 2'), findsOneWidget);
      expect(find.text('0:12'), findsOneWidget);

      player.calls.clear();
      await tester.tap(find.byTooltip('Pause'));
      await tester.tap(find.byTooltip('Next'));
      await tester.tap(find.byTooltip('Forward 10 seconds'));
      await tester.tap(find.byTooltip('Shuffle is off'));
      await tester.tap(find.byTooltip('Repeat: ${RepeatMode.off.label}'));
      await tester.pumpAndSettle();
      // Shuffle hands the list back with the one playing first, at the same place.
      expect(player.calls, ['pause', 'next', 'seek 22', 'load aaaaaaaaaaa,bbbbbbbbbbb  @0', 'repeat queue']);

      // The queue, with names looked up for what has not played yet.
      await tester.tapAt(tester.getBottomLeft(find.byType(Scaffold)) + const Offset(200, -15));
      await tester.pumpAndSettle();
      expect(find.text('Named bbbbbbbbbbb'), findsOneWidget);
      await tester.tap(find.text('Named bbbbbbbbbbb'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'playAt 1');
    });

    testWidgets('turned on its side the video fills the screen, and stood up it is the player again', (tester) async {
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      Future<void> hold((double, double, double) reading) async {
        tilt.add(reading);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
        tilt.add(reading);
        await tester.pumpAndSettle();
      }

      await hold((9.5, 0.5, 1));
      expect(find.byType(AppBar), findsNothing);
      expect(tester.getSize(find.byKey(const Key('yt-view'))), tester.view.physicalSize / tester.view.devicePixelRatio);
      await hold((0.5, 9.5, 1));
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byTooltip('Next'), findsOneWidget);
    });

    testWidgets('words need a key first, which is then remembered', (tester) async {
      await open(tester);
      await type(tester, 'one day');
      expect(find.byKey(const Key('yt-key')), findsOneWidget);
      expect(player.calls, isEmpty);
    });

    testWidgets('dim: the screen goes dark and locked, a long press brings it back', (tester) async {
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      screen.clear();
      await tester.tap(find.byKey(const Key('yt-dim')));
      await tester.pumpAndSettle();
      expect(screen, ['dim true']);
      expect(find.byTooltip('Pause'), findsNothing);
      expect(find.byKey(const Key('yt-view')), findsOneWidget, reason: 'the video stays on show');
      expect(tester.getSize(find.byKey(const Key('yt-view'))).width, greaterThanOrEqualTo(200));
      await tester.longPress(find.byKey(const Key('yt-lock')));
      await tester.pumpAndSettle();
      expect(screen.last, 'dim false');
      expect(find.byKey(const Key('yt-dim')), findsOneWidget);
    });

    testWidgets('it pauses when the app is left or the screen goes off, and the brightness is given back on leaving', (tester) async {
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      expect(screen, contains('keepOn true'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(player.calls.last, 'pause');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
      expect(screen, containsAll(['keepOn false', 'dim false']));
    });
  });
}
