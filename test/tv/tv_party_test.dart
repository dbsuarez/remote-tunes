
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/karaoke/lyric_look.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';
import 'package:remote_tunes/features/karaoke/party_video.dart';
import 'package:remote_tunes/features/tv/tv_models.dart';
import 'package:remote_tunes/features/youtube/youtube_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TvDisplayServer tv;
  late TvKaraokeEngine phone;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    final port = await tv.start(port: 0);
    phone = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
  });

  tearDown(() async {
    await phone.release();
    await tv.stop();
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 150 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue);
  }

  test('the TV keeps what the party stage shows between songs, and drops it on none', () async {
    phone.tellParty({'kind': 'idle', 'heading': 'RECENTLY PLAYED', 'rows': [{'n': 7, 't': 'Boom', 'a': 'Vengaboys'}]});
    await until(() => tv.display.party != null);
    expect(tv.display.party!['kind'], 'idle');
    phone.tellParty({'kind': 'score', 'singer': 'Ana', 'title': 'Boom', 'score': 91, 'votes': 2});
    await until(() => tv.display.party?['kind'] == 'score');
    // The party ended: its recap is kept until the party closes.
    phone.tellParty({'kind': 'recap', 'at': 0, 'songs': 1, 'singers': 1, 'minutes': 5, 'ranks': []});
    await until(() => tv.display.party?['kind'] == 'recap');
    phone.tellParty({'kind': 'none'});
    await until(() => tv.display.party == null);
    phone.tellParty({'kind': 'nonsense'});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(tv.display.party, isNull, reason: 'only the known kinds are kept');
  });

  test('the collage of a song is shown on the TV, and goes when the phone says so', () async {
    final jpg = Uint8List.fromList(List.generate(300, (i) => i % 256));
    phone.tellCollage(jpg);
    await until(() => tv.display.collage != null);
    expect(tv.display.collage, jpg);
    phone.tellCollage(null);
    await until(() => tv.display.collage == null);
  });

  test('a YouTube song of the party in quiet hours plays quieter on the TV too', () async {
    final heard = <double>[];
    final sub = tv.ytVolumes.listen(heard.add);
    phone.playVideo('dQw4w9WgXcQ', 'Never', volume: 0.4);
    await until(() => tv.display.yt != null);
    expect(tv.display.yt!.volume, 0.4);
    phone.videoVolume(1);
    await until(() => heard.isNotEmpty);
    expect(heard, [1.0]);
    await sub.cancel();
  });

  test('a karaoke song puts away the music or the video the TV was showing, and says what the song is', () async {
    tv.display
      ..cast = const TvCast(title: 'Old', artist: 'Song')
      ..yt = const TvYt(name: 'List', ids: ['abc'], start: 0);
    phone.song = (title: 'Waterloo', artist: 'ABBA');
    await phone.load(song().bytes);
    expect(tv.display.cast, isNull);
    expect(tv.display.yt, isNull);
    expect(tv.display.file, isNotNull);
    expect((tv.display.songTitle, tv.display.songArtist), ('Waterloo', 'ABBA'));
    expect(tv.display.look.layout, StageLayout.twoLines);
    phone.tellQueue('Waterloo', ['000007  -  Boom (Ana)']);
    await until(() => tv.display.kNext.isNotEmpty);
  });

  test('a YouTube song of the party plays on the TV, which tells how it goes', () async {
    final video = TvVideo('dQw4w9WgXcQ', phone, title: 'Never');
    await video.start();
    await until(() => tv.display.yt != null);
    expect((tv.display.yt!.party, tv.display.yt!.ids.single), (true, 'dQw4w9WgXcQ'));
    final waits = <bool>[];
    tv.ytPauses.listen(waits.add);
    await video.pause();
    await until(() => waits.contains(true));
    tv.ytSaid(const YtEvent(isPlaying: true, position: 12));
    await until(() => video.started && video.position == 12);
    tv.ytSaid(const YtEvent(isPlaying: false, position: 200, ended: true));
    await until(() => video.ended);
    await video.close();
    await until(() => tv.display.yt == null);
    // Stop on the remote.
    final other = TvVideo('aaaaaaaaaaa', phone, title: 'Other');
    await other.start();
    await until(() => tv.display.yt != null);
    tv.stopYt();
    await until(() => other.stopped);
    await other.close();
  });

  test('the owner can have the whole song on the TV instead of two rows', () async {
    SharedPreferences.setMockInitialValues({'karaoke_tv_scroll': true});
    await phone.load(song().bytes);
    expect(tv.display.look.layout, StageLayout.scroll);
  });

  test('the TV shows the words the way the phone does', () async {
    await phone.load(song().bytes);
    expect(tv.display.lyricLook, const LyricLook());
    await LyricLook.choose(style: LyricStyle.original, flow: false);
    addTearDown(() => LyricLook.current.value = const LyricLook());
    await phone.load(song().bytes);
    expect(tv.display.lyricLook, const LyricLook(style: LyricStyle.original, flow: false));
  });

  test('an engine that let the TV go says no more to it', () async {
    await phone.release();
    expect(phone.isLost, isTrue);
    await expectLater(phone.load(song().bytes), throwsA(anything));
  });

  testWidgets('the TV shows the words in two rows, only the background between songs, and who is next', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final server = TvDisplayServer(engine: FakeKaraokeEngine(), store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'TV', newPin: () => '1234');
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(name: 'TV', server: server)));
    Future<void> show(Map<String, Object?>? party) async {
      server.display.party = party;
      server.display.changed();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    }

    server.display
      ..phone = 'Phone'
      ..songTitle = 'Waterloo'
      ..songArtist = 'ABBA'
      ..file = song();
    await show(null);
    expect(find.byKey(const Key('tv-two-rows')), findsOneWidget);
    expect(find.byKey(const Key('tv-song-intro')), findsOneWidget);
    final words = tester.widgetList<Text>(find.descendant(of: find.byKey(const Key('tv-two-rows')), matching: find.byType(Text)));
    expect(words.map((w) => w.textSpan?.style?.fontSize ?? 0).reduce((a, b) => a > b ? a : b), greaterThan(75), reason: 'large on a TV however it counts its pixels');
    await show({'kind': 'next', 'singer': 'Ana', 'title': 'Boom', 'artist': 'Venga Boys'});
    expect(find.byKey(const Key('tv-party-next')), findsOneWidget);
    expect(find.byKey(const Key('tv-two-rows')), findsNothing);
    await show({'kind': 'count', 'n': 3});
    expect(find.byKey(const Key('tv-party-count')), findsOneWidget);
    await show({'kind': 'wait', 'title': 'Boom', 'artist': ''});
    expect(find.byKey(const Key('tv-party-wait')), findsOneWidget);
    await show({'kind': 'idle', 'typed': '145', 'title': 'Hark', 'artist': 'Choir'});
    expect(find.byKey(const Key('tv-party-typed')), findsOneWidget);
    expect(find.textContaining('Hark'), findsWidgets, reason: 'the song the number stands for');
    expect(find.text('Select a Song'), findsOneWidget);
    // A guest typing on their phone: whose number it is.
    await show({'kind': 'idle', 'typed': '145', 'by': 'Dante', 'title': 'Hark', 'artist': 'Choir'});
    expect(find.text('Dante is choosing'), findsOneWidget);
    await show({'kind': 'music', 'left': 12, 'of': 20});
    expect(find.byKey(const Key('tv-music-ring')), findsOneWidget, reason: 'the instrumental timer');
    expect(find.text('12'), findsOneWidget);
    expect(find.byKey(const Key('tv-party-select')), findsNothing, reason: 'the song goes on under it');
    await show({'kind': 'music', 'pause': {'title': 'Boom', 'artist': 'Venga Boys', 'singer': 'Ana', 'next': 'Ben  –  Hark'}});
    expect(find.byKey(const Key('tv-party-pause')), findsOneWidget, reason: 'a long break: the song again');
    expect(find.text('Ana is singing'), findsWidgets);
    expect(find.text('Next: Ben  –  Hark'), findsWidgets);
    await show({'kind': 'music', 'ready': {'singer': 'Ben', 'title': 'Hark'}});
    expect(find.byKey(const Key('tv-get-ready')), findsOneWidget, reason: 'the next singer is called');
    expect(find.text('GET READY'), findsWidgets);
    server.display
      ..file = null
      ..rows = const [];
    await show({'kind': 'idle'});
    expect(find.byKey(const Key('tv-party-select')), findsOneWidget);
    expect(find.byKey(const Key('tv-home')), findsNothing, reason: 'the party has the TV');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the TV draws the song table, then the score, over its screen', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TvDisplayServer(engine: FakeKaraokeEngine(), store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'TV', newPin: () => '1234');
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(name: 'TV', server: server)));
    await tester.pump(const Duration(milliseconds: 300));
    server.display.party = {'kind': 'idle', 'heading': 'TRY ONE OF THESE', 'rows': [{'n': 7, 't': 'Boom Boom', 'a': 'Vengaboys'}]};
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-party-select')), findsNothing, reason: 'the list has the whole screen');
    expect(find.text('Boom Boom'), findsOneWidget);
    server.display.party = {'kind': 'score', 'singer': 'Ana', 'title': 'Boom Boom', 'score': 91, 'votes': 2};
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('party-score')), findsOneWidget);
    // (In steps: the TV's count moves on with the pictures drawn, not past a long pause.)
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<Text>(find.byKey(const Key('party-score'))).data, '91');
    // The party ended: the recap has the whole screen.
    server.display.party = {
      'kind': 'recap', 'at': 0, 'songs': 3, 'singers': 2, 'minutes': 40,
      'star': {'name': 'Ana', 'average': 90}, 'best': {'singer': 'Ana', 'title': 'Boom Boom', 'score': 91},
      'ranks': [{'name': 'Ana', 'sung': 2, 'best': 91, 'average': 90}],
    };
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-party-recap')), findsOneWidget);
    expect(find.byKey(const Key('recap-star')), findsOneWidget);
    expect(find.text('3 songs • 2 singers • 40 min'), findsOneWidget);
    // A phone's party: the TV does not know when it closes; Back closes the recap here.
    expect(find.byKey(const Key('tv-recap-closing')), findsNothing);
    expect(find.text('Press Back to close'), findsOneWidget);
    // The TV's own party says it closes, and counts down.
    server.display.party = {...server.display.party!, 'name': 'Aaliyah-oke!', 'closesIn': 25};
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Aaliyah-oke! is closing in 25'), findsOneWidget);
    expect(find.text('Press Back to close now'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Aaliyah-oke! is closing in 23'), findsOneWidget);
    // Other keys do nothing while it shows; Back closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-party-recap')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-party-recap')), findsNothing);
    // A song's photos show over everything until the phone takes them away.
    server.display.collage = Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xD9]);
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-collage')), findsOneWidget);
    server.display.collage = null;
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-collage')), findsNothing);
    tester.takeException(); // the made-up picture cannot be drawn
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
