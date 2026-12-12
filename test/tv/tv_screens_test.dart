import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/theme/skin.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_models.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:remote_tunes/features/tv/tv_youtube.dart';
import 'package:remote_tunes/features/youtube/youtube_player.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Yt implements YtPlayer {
  final events0 = StreamController<YtEvent>.broadcast();
  YtRequest? loaded;
  final calls = <String>[];

  @override
  Widget get view => const SizedBox(key: Key('fake-yt-view'));
  @override
  Stream<YtEvent> get events => events0.stream;
  @override
  Future<void> load(YtRequest request) async => loaded = request;
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> playAt(int index) async => calls.add('at$index');
  @override
  Future<void> seek(int seconds) async => calls.add('seek$seconds');
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setRepeat(RepeatMode mode) async {}
  @override
  void dispose() => events0.close();
}

void main() {
  late TvDisplayServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = TvDisplayServer(engine: FakeKaraokeEngine(), store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'Living room', newPin: () => '4821');
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(server: server, exitable: false)));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  void casting() {
    server.display
      ..cast = const TvCast(title: 'Killing in the Name', artist: 'Rage', durationMs: 200000)
      ..queue = const [TvQueueItem(id: 7, title: 'Bulls on Parade', artist: 'Rage'), TvQueueItem(id: 8, title: 'Guerrilla Radio', artist: 'Rage')]
      ..phone = 'Dan phone'
      ..playing = true;
    server.display.changed();
  }

  test('the skin and the rows of a message are read back', () {
    final skin = skinFromTv(skinToTv(Skin.builtIns[1]));
    expect(skin?.primary, Skin.builtIns[1].primary);
    expect(skin?.surface, Skin.builtIns[1].surface);
    expect(skinFromTv({'bg': 1}), isNull, reason: 'an incomplete skin is not used');
    expect(tvEncode(TvTo.skin, skinToTv(Skin.remoteTunes)), contains('"primary"'));
  });

  testWidgets('the Queue pill opens "Next in the queue" with the songs that follow, and Back closes it first', (tester) async {
    await open(tester);
    casting();
    await tester.pump();
    expect(find.byKey(const Key('tv-queue')), findsNothing);
    await tester.tap(find.byKey(const Key('tv-pill-queue')));
    await tester.pump();
    expect(find.byKey(const Key('tv-queue')), findsOneWidget);
    expect(find.text('Next in the queue'), findsOneWidget);
    expect(find.text('Bulls on Parade'), findsOneWidget);
    expect(find.text('Guerrilla Radio'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-queue')), findsNothing);
    expect(server.display.cast, isNotNull, reason: 'Back closed the card, not the song');
    await close(tester);
  });

  testWidgets('the words and the queue take turns: there is no room for both', (tester) async {
    await open(tester);
    casting();
    server.display.castLines = const [(0, 'Some words')];
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-pill-queue')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-pill-words')));
    await tester.pump();
    expect(find.byKey(const Key('tv-cast-words')), findsOneWidget);
    expect(find.byKey(const Key('tv-queue')), findsNothing);
    await tester.tap(find.byKey(const Key('tv-pill-queue')));
    await tester.pump();
    expect(find.byKey(const Key('tv-cast-words')), findsNothing);
    expect(find.byKey(const Key('tv-queue')), findsOneWidget);
    await close(tester);
  });

  testWidgets('Dark mode dims the screen and Back brings it back', (tester) async {
    await open(tester);
    casting();
    await tester.pump();
    expect(find.byKey(const Key('tv-dim')), findsNothing);
    await tester.tap(find.byKey(const Key('tv-pill-dark')));
    await tester.pump();
    expect(find.byKey(const Key('tv-dim')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-dim')), findsNothing);
    await close(tester);
  });

  testWidgets('the screens take their colours from the skin the phone sent', (tester) async {
    await open(tester);
    server.display.skin = Skin.builtIns[1];
    casting();
    await tester.pump();
    final decorated = tester.widgetList<DecoratedBox>(find.descendant(of: find.byKey(const Key('tv-cast')), matching: find.byType(DecoratedBox)));
    expect(decorated.isNotEmpty, isTrue);
    final bar = tester.widget<LinearProgressIndicator>(find.descendant(of: find.byKey(const Key('tv-cast')), matching: find.byType(LinearProgressIndicator)));
    expect(bar.color, Skin.builtIns[1].primary);
    await close(tester);
  });

  testWidgets('with the phone linked and rows to choose from, the home screen shows; its banner follows the card the arrows are on', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [
        TvRow(title: 'Tube-oke lists', cards: [TvCard(kind: 'yt', id: 'Dantes', title: "Dante's List", sub: '100 videos'), TvCard(kind: 'yt', id: 'World', title: "cha0s' World", sub: '193 videos')]),
        TvRow(title: 'Your playlists', cards: [TvCard(kind: 'playlist', id: '3', title: 'Road trip', sub: '12 songs')]),
      ];
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    expect(find.text('Tube-oke lists'), findsOneWidget);
    expect(find.text('Your playlists'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('tv-banner'))).data, "Dante's List");
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('tv-banner'))).data, "cha0s' World");
    await close(tester);
  });

  testWidgets('no phone, or nothing to choose from: the waiting page, not an empty home', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    server.display.phone = 'Dan phone';
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-home')), findsNothing, reason: 'rows have not come (karaoke has none)');
    await close(tester);
  });

  testWidgets('search: what the phone types fills the box, and the results are cards; Back leaves the search', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-tab-search')));
    await tester.pump();
    expect(find.byKey(const Key('tv-search')), findsOneWidget);
    server.display.typed.value = 'rage';
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('tv-search'))).controller!.text, 'rage');
    server.display.results = const [TvCard(kind: 'song', id: '9', title: 'Killing in the Name', sub: 'Rage')];
    server.display.changed();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Killing in the Name'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-search')), findsNothing);
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    await close(tester);
  });

  testWidgets('the library: groups on the left, a list on the right, one level deeper at a time, Back goes up then home', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-tab-library')));
    await tester.pump();
    expect(find.byKey(const Key('tv-library')), findsOneWidget);
    expect(find.byKey(const Key('tv-cat-artists')), findsOneWidget);
    final playlists = server.display.lists['cat|playlists']!;
    expect(playlists.loading, isTrue, reason: 'the first page was asked for');
    playlists
      ..cards.add(const TvCard(kind: 'playlist', id: '3', title: 'Road trip', sub: '2 songs'))
      ..total = 1
      ..loading = false;
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-library-item-0')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('tv-library-title'))).data, 'Road trip');
    final songs = server.display.lists['playlist|3']!;
    songs
      ..cards.addAll(const [TvCard(kind: 'song', id: '7', title: 'Bulls on Parade', sub: 'Rage'), TvCard(kind: 'song', id: '8', title: 'Guerrilla Radio', sub: 'Rage')])
      ..total = 2
      ..loading = false;
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-play-all')), findsOneWidget);
    expect(find.byKey(const Key('tv-shuffle-all')), findsOneWidget);
    expect(find.text('Bulls on Parade'), findsOneWidget);
    expect(find.byKey(const Key('tv-next-0')), findsOneWidget);
    expect(find.byKey(const Key('tv-queue-add-1')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('tv-library-title'))).data, 'Playlists');
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-library')), findsNothing);
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    await close(tester);
  });

  testWidgets('Back on the song that plays goes to the library (the music goes on), and Back there returns to it', (tester) async {
    await open(tester);
    casting();
    server.display.rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    await tester.pump();
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
    }

    await back();
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    expect(find.byKey(const Key('tv-cast')), findsNothing);
    expect((server.display.phone, server.display.cast?.title), ('Dan phone', 'Killing in the Name'), reason: 'nothing stopped');
    expect(find.textContaining('Now playing:  Killing in the Name'), findsOneWidget);
    // A playlist of the library; then the song, and back to the same place.
    await tester.tap(find.byKey(const Key('tv-tab-library')));
    await tester.pump();
    server.display.lists['cat|playlists']!
      ..cards.add(const TvCard(kind: 'playlist', id: '3', title: 'Road trip', sub: '2 songs'))
      ..total = 1
      ..loading = false;
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-library-item-0')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-now-strip')));
    await tester.pump();
    expect(find.byKey(const Key('tv-cast')), findsOneWidget);
    await back();
    expect(tester.widget<Text>(find.byKey(const Key('tv-library-title'))).data, 'Road trip');
    // A song chosen there is shown.
    server.display.lists['playlist|3']!
      ..cards.add(const TvCard(kind: 'song', id: '7', title: 'Bulls on Parade', sub: 'Rage'))
      ..total = 1
      ..loading = false;
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-library-item-0')));
    await tester.pump();
    expect(find.byKey(const Key('tv-cast')), findsOneWidget);
    // Up, up, home, and then the song again.
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(const Key('tv-home')), i == 0 ? findsNothing : findsOneWidget);
      await back();
    }
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    await back();
    expect(find.byKey(const Key('tv-cast')), findsOneWidget);
    expect(server.display.phone, 'Dan phone');
    await close(tester);
  });

  testWidgets('the home screen: Back twice, or Disconnect, lets the phone go', (tester) async {
    await open(tester);
    void home() {
      server.display
        ..phone = 'Dan phone'
        ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
      server.display.changed();
    }

    home();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    expect(find.byKey(const Key('tv-sure')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    home();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-disconnect')));
    await tester.pump();
    expect(find.byKey(const Key('tv-waiting')), findsOneWidget);
    await close(tester);
  });

  testWidgets('the remote: the arrows never fall off the buttons, and they leave the search box again', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    server.display.changed();
    await tester.pump();
    await tester.pump();
    bool on(String key) {
      final f = FocusManager.instance.primaryFocus;
      var found = false;
      f?.context?.visitAncestorElements((e) => !(found = e.widget.key == Key(key)));
      return found;
    }

    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump();
      await tester.pump();
    }

    await press(LogicalKeyboardKey.arrowUp);
    expect(on('tv-tab-home'), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(on('tv-tab-karaoke'), isTrue, reason: 'not the whole screen: the ring would vanish');
    await press(LogicalKeyboardKey.select);
    server.display.lists['karaoke|']!
      ..cards.addAll([for (var i = 0; i < 5; i++) TvCard(kind: 'ksong', id: '$i', title: 'Song $i', sub: '00000$i')])
      ..total = 5
      ..loading = false;
    server.display.changed();
    await tester.pump();
    await press(LogicalKeyboardKey.arrowDown);
    expect(on('tv-karaoke-search'), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(on('tv-karaoke-item-0'), isTrue, reason: 'down leaves the search box');
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    expect(on('tv-karaoke-reserve-1'), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowUp);
    expect(on('tv-karaoke-search') || on('tv-karaoke-type-on-phone'), isTrue, reason: 'up from the first song: the row above');
    if (on('tv-karaoke-type-on-phone')) await press(LogicalKeyboardKey.arrowLeft);
    expect(on('tv-karaoke-search'), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(on('tv-karaoke-type-on-phone'), isTrue, reason: 'right leaves an empty box');
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowUp);
    expect(on('tv-tab-library') || on('tv-tab-karaoke'), isTrue, reason: 'up leaves it for the tabs');
    await close(tester);
  });

  testWidgets('a keyboard on the TV: a number opens the Karaoke tab and goes into its box; Enter reserves that number', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    server.display.changed();
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('tv-karaoke')), findsOneWidget);
    final box = tester.widget<TextField>(find.byKey(const Key('tv-karaoke-search')));
    expect(box.controller!.text, '3');
    expect(box.focusNode!.hasFocus, isTrue, reason: 'the rest is typed in the box itself');
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4, platform: 'android'); // in the box: the box types it (in a test, nothing)
    box.controller!.text = '3416';
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(server.display.karaokeFromTv, isTrue);
    expect(server.log.lines.last, allOf(contains('kreserve'), contains('3416'), contains('typed')), reason: 'the phone reads it as a Reyna number when that is on');
    expect(find.byKey(const Key('tv-karaoke-said')), findsOneWidget);
    await close(tester);
  });

  testWidgets('a keyboard on the TV during a party of the phone: numbers, Enter and Backspace go to its keypad; what is typed shows over a song', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..partyOn = true
      ..party = const {'kind': 'idle'};
    server.display.changed();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    expect(server.log.lines.last, contains('digit7'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(server.log.lines.last, contains('digit7'), reason: 'nothing typed yet on the phone: Enter is not sent');
    server.display.party = const {'kind': 'typing', 'typed': '7', 'title': 'Imagine', 'artist': 'John Lennon'};
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-party-typing')), findsOneWidget);
    expect(find.text('000007'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(server.log.lines.last, contains('kdel'));
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    expect(server.log.lines.last, contains('kres'));
    await close(tester);
  });

  testWidgets('karaoke on the TV: the songs of the phone, OK sings one, the small button reserves it, Back goes home', (tester) async {
    await open(tester);
    server.display
      ..phone = 'Dan phone'
      ..rows = const [TvRow(title: 'Recently played', cards: [TvCard(kind: 'song', id: '1', title: 'Song', sub: 'Artist')])];
    server.display.changed();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tv-tab-karaoke')));
    await tester.pump();
    expect(find.byKey(const Key('tv-karaoke')), findsOneWidget);
    final list = server.display.lists['karaoke|']!;
    expect(list.loading, isTrue, reason: 'the first page was asked for');
    list
      ..cards.addAll(const [TvCard(kind: 'ksong', id: '145', title: 'Bohemian Rhapsody', sub: '000145  –  Queen'), TvCard(kind: 'ksong', id: '7', title: 'Imagine', sub: '000007')])
      ..total = 2
      ..loading = false;
    server.display.changed();
    await tester.pump();
    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tv-karaoke-reserve-1')));
    await tester.pump();
    expect(find.byKey(const Key('tv-karaoke-said')), findsOneWidget);
    expect(find.byKey(const Key('tv-karaoke-waiting')), findsNothing, reason: 'nothing is singing or waiting');
    server.display
      ..kNow = '000145  –  Bohemian Rhapsody  –  Queen'
      ..kNext = const ['000007  –  Imagine'];
    server.display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-karaoke-waiting')), findsOneWidget);
    expect(find.textContaining('Bohemian Rhapsody  –  Queen'), findsOneWidget);
    expect(find.text('1.  000007  –  Imagine'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tv-karaoke-item-0')));
    await tester.pump();
    expect(server.display.karaokeFromTv, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('tv-karaoke')), findsNothing);
    expect(find.byKey(const Key('tv-home')), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Tube-oke list: the TV loads the ids into the player; the bar has the buttons; Stop ends it', (tester) async {
    final player = _Yt();
    // The screen builds the real player by default; the widget is tried with a fake one by itself.
    var stopped = false;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TvYoutubeForTest(player: player, onStop: () => stopped = true),
      ),
    ));
    await tester.pump();
    expect(player.loaded?.videos, ['aaaaaaaaaaa', 'bbbbbbbbbbb']);
    expect(find.byKey(const Key('fake-yt-view')), findsOneWidget);
    player.events0.add(const YtEvent(title: 'Three Little Birds', author: 'Bob Marley', isPlaying: true, position: 18, duration: 192, index: 0));
    await tester.pump();
    expect(find.text('Three Little Birds'), findsOneWidget);
    expect(find.text('0:18'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tv-yt-next')));
    await tester.tap(find.byKey(const Key('tv-yt-play')));
    await tester.tap(find.byKey(const Key('tv-yt-stop')));
    await tester.pump();
    expect(player.calls, ['next', 'pause']);
    expect(stopped, isTrue);
    await tester.pump(const Duration(seconds: 8));
  });
}
