import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/core/app_orientation.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/features/music/landscape_player.dart';
import 'package:remote_tunes/features/youtube/youtube_browser.dart';
import 'package:remote_tunes/features/youtube/youtube_player.dart';
import 'package:remote_tunes/features/youtube/youtube_screen.dart';
import 'package:remote_tunes/features/youtube/youtube_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeYtPlayer implements YtPlayer {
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

class _Browser implements YtBrowser {
  final tapped = StreamController<String>.broadcast();
  final came = StreamController<YtPage>.broadcast();
  int backs = 0;
  bool canGoBack = false;

  @override
  Widget get view => const ColoredBox(key: Key('yt-browser-view'), color: Colors.blueGrey);
  @override
  Stream<String> get opened => tapped.stream;
  @override
  Stream<YtPage> get pages => came.stream;
  @override
  Future<bool> back() async {
    backs++;
    return canGoBack;
  }

  @override
  void dispose() {}
}

/// Searching with the key is what most of these try; the ones about the site say so.
const _withKey = {'rt.youtube.browser': false};

void main() {
  test('what the page is asked before it is ready is kept, and said once it is (the last of each kind)', () async {
    final ran = <String>[];
    final orders = YtOrders((s) async => ran.add(s));
    await orders.say('load', 'play A');
    await orders.say('repeat', 'loop');
    await orders.say('load', 'play B');
    expect(ran, isEmpty);
    await orders.opened();
    expect(ran, ['loop', 'play B']);
    await orders.opened();
    expect(ran, hasLength(2), reason: 'said once');
    await orders.say('load', 'play C');
    expect(ran.last, 'play C');
  });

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
    late FakeYtPlayer player;
    late _Browser browser;
    final screen = <String>[];
    var stopped = 0;
    String? carried;
    http.Client? client;
    Uint8List? saved;
    Uint8List? chosen;
    Future<bool> Function(String, List<String>)? toTv;

    late StreamController<(double, double, double)> tilt;

    setUp(() {
      tilt = StreamController<(double, double, double)>.broadcast();
      TiltWatcher.sensor = () => tilt.stream;
      SharedPreferences.setMockInitialValues({..._withKey});
      browser = _Browser();
      player = FakeYtPlayer();
      screen.clear();
      stopped = 0;
      carried = null;
      client = null;
      saved = null;
      chosen = null;
      toTv = null;
    });

    Future<void> open(WidgetTester tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/screen'), (c) async {
        screen.add('${c.method} ${c.arguments}');
        return null;
      });
      await tester.pumpWidget(MaterialApp(home: YouTubeScreen(player: () => player, beforePlaying: () async => stopped++, sendToTv: toTv, bundled: () async => carried, client: client, browser: () => browser, saveFile: (name, bytes) async {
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
      player = FakeYtPlayer();
      await open(tester);
      expect(player.calls, ['load ccccccccccc  @0']);
    });

    testWidgets('shuffle and repeat are remembered, and a list then starts shuffled with the one asked for first', (tester) async {
      SharedPreferences.setMockInitialValues({..._withKey, 'rt.youtube.shuffle': true, 'rt.youtube.repeat': 'one'});
      final many = [for (var i = 0; i < 30; i++) 'v${i.toString().padLeft(10, '0')}'];
      carried = jsonEncode({
        'lists': [
          {'name': 'Long', 'videos': many}
        ]
      });
      await open(tester);
      final load = player.calls.firstWhere((c) => c.startsWith('load '));
      final played = load.split(' ')[1].split(',');
      expect(played.first, many.first);
      expect(played.toSet(), many.toSet());
      expect(played, isNot(many), reason: 'the rest are shuffled');
      expect(player.calls, contains('repeat one'));
      expect(find.byTooltip('Shuffle is on'), findsOneWidget);
      expect(find.byTooltip('Repeat: ${RepeatMode.one.label}'), findsOneWidget);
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

    testWidgets('a list can be sent to the TV from the menu; with no TV linked it says so', (tester) async {
      carried = lists();
      final sent = <(String, List<String>)>[];
      var linked = false;
      toTv = (name, ids) async {
        sent.add((name, ids));
        return linked;
      };
      await open(tester);
      await menu(tester, 'Play a list on the TV');
      await tester.tap(find.byKey(const Key('yt-tv-World')));
      await tester.pumpAndSettle();
      expect(sent.single.$1, 'World');
      expect(find.textContaining('No TV is linked'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      linked = true;
      await menu(tester, 'Play a list on the TV');
      await tester.tap(find.byKey(const Key('yt-tv-World')));
      await tester.pumpAndSettle();
      expect(find.textContaining('is playing on the TV'), findsOneWidget);
    });

    testWidgets('the menu has no TV entry on a phone that cannot send to one', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('yt-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Play a list on the TV'), findsNothing);
    });

    testWidgets('lists are exported with the names known, and imported on another phone', (tester) async {
      SharedPreferences.setMockInitialValues({..._withKey, 'rt.youtube.titles': jsonEncode({'aaaaaaaaaaa': ['A name', 'A band'], 'zzzzzzzzzzz': ['Not in a list', '']})});
      carried = lists();
      await open(tester);
      await menu(tester, 'Export lists');
      final file = jsonDecode(utf8.decode(saved!)) as Map;
      expect([for (final l in file['lists'] as List) l['name']], ['Mine', 'World']);
      expect((file['titles'] as Map).keys, ['aaaaaaaaaaa']);

      // The other phone: nothing of its own.
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({..._withKey});
      carried = null;
      player = FakeYtPlayer();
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
      player = FakeYtPlayer();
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
      SharedPreferences.setMockInitialValues({..._withKey, 'rt.youtube.key': 'KEY'});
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

    testWidgets('kept upright, turned on its side the video fills the screen, and stood up it is the player again', (tester) async {
      AppOrientation.setFollowPhone(false);
      addTearDown(AppOrientation.reset);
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

    testWidgets('turning with the phone, the screen on its side fills with the video, and stood up it is the player again', (tester) async {
      AppOrientation.reset();
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 892);
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      expect(find.byType(AppBar), findsOneWidget);
      tester.view.physicalSize = const Size(892, 412);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(tester.getSize(find.byKey(const Key('yt-view'))), const Size(892, 412));
      tester.view.physicalSize = const Size(412, 892);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('a phone already on its side plays the first video full screen', (tester) async {
      AppOrientation.reset();
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(892, 412);
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('a tablet held sideways keeps the player and its bar', (tester) async {
      AppOrientation.reset();
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      await open(tester);
      await type(tester, 'https://youtu.be/WRmBChQjZPs');
      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('the Karaoke button looks for karaoke versions', (tester) async {
      final asked = <String?>[];
      client = MockClient((r) async {
        asked.add(r.url.queryParameters['q']);
        return http.Response(jsonEncode({'items': <Object>[]}), 200);
      });
      SharedPreferences.setMockInitialValues({..._withKey, 'rt.youtube.key': 'K'});
      carried = null;
      await open(tester);
      await tester.tap(find.byKey(const Key('yt-karaoke')));
      await tester.pumpAndSettle();
      await type(tester, 'Waterloo');
      await type(tester, 'Waterloo karaoke version');
      expect(asked, ['Waterloo karaoke', 'Waterloo karaoke version']);
    });

    group('on the YouTube site', () {
      const onSite = <String, Object>{'rt.youtube.browser': true};

      Future<void> openSite(WidgetTester tester, {Map<String, Object> more = const {}}) async {
        SharedPreferences.setMockInitialValues({...onSite, ...more});
        await open(tester);
      }

      Future<Map> kept() async => jsonDecode((await SharedPreferences.getInstance()).getString('rt.youtube.lists')!) as Map;

      testWidgets('a tapped video plays in the app\'s player, and is what opens next time', (tester) async {
        await openSite(tester);
        expect(find.byKey(const Key('yt-browser-view')), findsOneWidget);
        browser.tapped.add('aaaaaaaaaaa');
        await tester.pumpAndSettle();
        expect(player.calls, ['load aaaaaaaaaaa  @0']);
        expect(find.byKey(const Key('yt-view')), findsOneWidget);
        expect(find.byKey(const Key('yt-browser-view')), findsNothing);
        expect(find.byTooltip('Play'), findsOneWidget, reason: 'the app\'s own Now Playing');
        expect((await SharedPreferences.getInstance()).getString('rt.youtube.last'), 'https://www.youtube.com/watch?v=aaaaaaaaaaa');
      });

      testWidgets('saving songs: the ones tapped go in the chosen list and none plays, until it is switched off', (tester) async {
        await openSite(tester);
        await tester.tap(find.byKey(const Key('yt-save-mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-new-list')));
        await tester.pumpAndSettle();
        await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Party');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('Saving to "Party"'), findsOneWidget);
        browser.tapped
          ..add('aaaaaaaaaaa')
          ..add('bbbbbbbbbbb');
        await tester.pumpAndSettle();
        expect(player.calls, isEmpty);
        expect(((await kept())['lists'] as List).last, containsPair('videos', ['aaaaaaaaaaa', 'bbbbbbbbbbb']));
        await tester.tap(find.byKey(const Key('yt-save-mode')));
        await tester.pumpAndSettle();
        browser.tapped.add('ccccccccccc');
        await tester.pumpAndSettle();
        expect(player.calls, ['load ccccccccccc  @0']);
        await tester.tap(find.byKey(const Key('yt-browse')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-mini-add')), findsOneWidget);
      });

      testWidgets('with something playing, the search is closed by the cross or by Now playing, and opened by the magnifier', (tester) async {
        await openSite(tester);
        expect(find.byKey(const Key('yt-close-search')), findsNothing, reason: 'nothing is playing to go back to');
        browser.tapped.add('aaaaaaaaaaa');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-close-search')), findsNothing);
        await tester.tap(find.byTooltip('Search and lists'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-browser-view')), findsOneWidget);
        expect(find.text('Now playing'), findsOneWidget);
        await tester.tap(find.byKey(const Key('yt-close-search')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-browser-view')), findsNothing);
        await tester.tap(find.byTooltip('Search and lists'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Now playing'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-browser-view')), findsNothing);
        expect(find.byTooltip('Play'), findsOneWidget);
      });

      testWidgets('back goes back in the browser first, then to the player, then out', (tester) async {
        await openSite(tester);
        browser.tapped.add('aaaaaaaaaaa');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-browse')));
        await tester.pumpAndSettle();
        browser.canGoBack = true;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(browser.backs, 1);
        expect(find.byKey(const Key('yt-browser-view')), findsOneWidget, reason: 'it went back a page');
        browser.canGoBack = false;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-browser-view')), findsNothing, reason: 'then the player');
        expect(find.byTooltip('Play'), findsOneWidget);
      });

      testWidgets('a playlist page is saved as a list with the key, and a channel as its uploads', (tester) async {
        final asked = <String>[];
        client = MockClient((r) async {
          asked.add(r.url.queryParameters['playlistId']!);
          return http.Response(
              jsonEncode({
                'items': [
                  {'contentDetails': {'videoId': 'aaaaaaaaaaa'}},
                  {'contentDetails': {'videoId': 'bbbbbbbbbbb'}},
                ]
              }),
              200);
        });
        await openSite(tester, more: {'rt.youtube.key': 'KEY'});
        expect(find.byKey(const Key('yt-page-save')), findsNothing, reason: 'a results page is not one to keep');
        browser.came.add(const YtPage(url: 'https://m.youtube.com/playlist?list=PLabc', title: 'Road trip - YouTube', canonical: 'https://www.youtube.com/playlist?list=PLabc'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-page-save')));
        await tester.pumpAndSettle();
        expect(asked, ['PLabc']);
        expect(find.text('Saved "Road trip" (2 songs).'), findsOneWidget);
        expect(find.widgetWithText(ActionChip, 'Road trip'), findsOneWidget);
        expect(((await kept())['lists'] as List).single['videos'], ['aaaaaaaaaaa', 'bbbbbbbbbbb']);

        browser.came.add(const YtPage(url: 'https://m.youtube.com/@band', title: 'The Band - YouTube', channel: 'UCabcdefghijklmnopqrstuv'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-page-save')));
        await tester.pumpAndSettle();
        expect(asked.last, 'UUabcdefghijklmnopqrstuv');
        expect(find.widgetWithText(ActionChip, 'The Band'), findsOneWidget);
      });

      testWidgets('without a key the player is asked for the playlist, and the list is kept once it says what is in it', (tester) async {
        await openSite(tester);
        browser.came.add(const YtPage(url: 'https://m.youtube.com/playlist?list=PLabc', title: 'Mix - YouTube', canonical: 'https://www.youtube.com/playlist?list=PLabc'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-page-save')));
        await tester.pumpAndSettle();
        expect(player.calls, ['load  PLabc @0']);
        player.said.add(const YtEvent(videoId: 'aaaaaaaaaaa', title: 'One', index: 0, videos: ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc']));
        await tester.pumpAndSettle();
        final list = ((await kept())['lists'] as List).single as Map;
        expect(list['name'], 'Mix');
        expect(list['videos'], ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc']);
        expect(list['playlist'], 'PLabc');
      });

      testWidgets('a playlist the player refuses says what to do', (tester) async {
        await openSite(tester);
        browser.came.add(const YtPage(url: 'https://m.youtube.com/playlist?list=PLabc', title: 'Mix - YouTube', canonical: 'https://www.youtube.com/playlist?list=PLabc'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-page-save')));
        await tester.pumpAndSettle();
        player.said.add(YtEvent(problem: ytProblemFor(2, asPlaylist: true)));
        await tester.pumpAndSettle();
        expect(find.textContaining('will not open this one'), findsOneWidget);
        expect(((await SharedPreferences.getInstance()).getString('rt.youtube.lists')), isNull);
      });

      testWidgets('the player\'s Add puts the song in a new list, then in that list again is said so', (tester) async {
        await openSite(tester);
        browser.tapped.add('aaaaaaaaaaa');
        await tester.pumpAndSettle();
        player.said.add(const YtEvent(videoId: 'aaaaaaaaaaa', title: 'A song', author: 'A band', isPlaying: true, index: 0, videos: ['aaaaaaaaaaa']));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('yt-new-list')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('yt-name')), 'Mine now');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Added to "Mine now".'), findsOneWidget);
        expect(((await kept())['lists'] as List).single['videos'], ['aaaaaaaaaaa']);

        await tester.tap(find.byKey(const Key('yt-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mine now'));
        await tester.pumpAndSettle();
        expect(find.text('It is in "Mine now" already.'), findsOneWidget);
      });

      testWidgets('my lists: rename, take a song out, delete', (tester) async {
        carried = jsonEncode({
          'lists': [
            {'name': 'First', 'playlist': 'PL1', 'videos': ['aaaaaaaaaaa', 'bbbbbbbbbbb']},
            {'name': 'Second', 'videos': ['ccccccccccc']},
          ]
        });
        client = MockClient((r) async => http.Response(jsonEncode({'title': 'Name of ${r.url.queryParameters['url']!.split('=').last}', 'author_name': 'Someone'}), 200));
        await openSite(tester, more: {'rt.youtube.last': 'nothing'});
        await tester.tap(find.byKey(const Key('yt-my-lists')));
        await tester.pumpAndSettle();
        expect(find.text('2 songs'), findsOneWidget);
        await tester.tap(find.text('First'));
        await tester.pumpAndSettle();
        expect(find.text('Name of bbbbbbbbbbb'), findsOneWidget, reason: 'names are looked up');

        await tester.tap(find.byKey(const Key('yt-remove-0')));
        await tester.pumpAndSettle();
        expect(find.text('Name of aaaaaaaaaaa'), findsNothing);
        var lists = (await kept())['lists'] as List;
        expect(lists.first['videos'], ['bbbbbbbbbbb']);
        expect(lists.first.containsKey('playlist'), isFalse, reason: 'a changed list is the owner\'s, not YouTube\'s');

        await tester.tap(find.byTooltip('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('yt-name')), 'Renamed');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Renamed'), findsOneWidget);

        await tester.tap(find.byTooltip('Delete the list'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        lists = (await kept())['lists'] as List;
        expect([for (final l in lists) l['name']], ['Second']);
        expect(find.text('Second'), findsOneWidget, reason: 'back to the lists');
      });

      testWidgets('a song picked in a list plays from there', (tester) async {
        carried = jsonEncode({
          'lists': [
            {'name': 'First', 'videos': ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc']},
          ]
        });
        await openSite(tester, more: {'rt.youtube.last': 'nothing'});
        await tester.tap(find.byKey(const Key('yt-my-lists')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('First'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Video 2'));
        await tester.pumpAndSettle();
        expect(player.calls.last, 'load aaaaaaaaaaa,bbbbbbbbbbb,ccccccccccc  @1');
      });

      testWidgets('the menu switches to searching with a key, and back', (tester) async {
        await openSite(tester);
        await tester.tap(find.byKey(const Key('yt-menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Search with my key instead'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('yt-input')), findsOneWidget);
        expect(find.byKey(const Key('yt-browser-view')), findsNothing);
        expect((await SharedPreferences.getInstance()).getBool('rt.youtube.browser'), isFalse);
      });
    });

    testWidgets('a search result can be added to a list', (tester) async {
      SharedPreferences.setMockInitialValues({..._withKey, 'rt.youtube.key': 'KEY'});
      client = MockClient((r) async => http.Response(
          jsonEncode({
            'items': [
              {'id': {'videoId': 'aaaaaaaaaaa'}, 'snippet': {'title': 'Found', 'channelTitle': 'Band'}},
            ]
          }),
          200));
      await open(tester);
      await type(tester, 'one day');
      await tester.tap(find.byKey(const Key('yt-result-add-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('yt-new-list')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('yt-name')), 'Searched');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Added to "Searched".'), findsOneWidget);
      final saved = jsonDecode((await SharedPreferences.getInstance()).getString('rt.youtube.lists')!) as Map;
      expect((saved['lists'] as List).single['videos'], ['aaaaaaaaaaa']);
      expect(jsonDecode((await SharedPreferences.getInstance()).getString('rt.youtube.titles')!), containsPair('aaaaaaaaaaa', ['Found', 'Band']));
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
