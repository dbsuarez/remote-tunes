import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/core/protocol/library_models.dart' show RemoteLyrics;
import 'package:remote_tunes/features/karaoke/party_mp3s.dart';
import 'party_stage_test.dart' show FakeAudio;
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/tv/tv_copy.dart' show remoteTunesRoot;
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_aware_engine.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/tv/cast_player.dart';
import 'package:remote_tunes/features/tv/music_cast.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

/// A whole party, on a pretend phone and a pretend TV side by side, talking over a real network that can be cut: what the person
/// at the TV sees is looked at all along. It is here to catch what the small tests do not: one thing happening during another.

class _Library implements PlayerLibrary {
  @override
  Future<Uint8List?> artThumbnail(int songId, {int? size}) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The phone's music.
class _Music implements QueueAwareEngine {
  final _states = StreamController<PlaybackState>.broadcast();
  @override
  PlaybackState state = const PlaybackState(songId: 1, title: 'Radio song', artist: 'Band', durationSeconds: 200, positionSeconds: 5, isPlaying: true);
  bool silent = false;

  void _emit(bool playing) {
    state = state.copyWith(isPlaying: playing);
    _states.add(state);
  }

  @override
  PlayableSong? get currentSong => const PlayableSong(id: 1, title: 'Radio song', artist: 'Band', album: 'A', filePath: '/m/one.mp3');
  @override
  PlayableSong? get upcomingSong => null;
  @override
  Stream<PlaybackState> get states => _states.stream;
  @override
  int get fadingInMs => 0;
  @override
  ({int atMs, int overMs})? get endFade => null;
  @override
  int? get clockMs => null;
  @override
  Future<void> setSilent(bool silent) async => this.silent = silent;
  @override
  Future<void> pause() async => _emit(false);
  @override
  Future<void> play() async => _emit(true);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The TV's music player.
class _TvMusic implements CastPlayer {
  @override
  bool completed = false;
  @override
  Future<void> setVolume(double value) async {}
  @override
  int positionMs = 0;
  @override
  bool playing = false;
  String? loaded;
  @override
  Future<void> load(String url, {int startMs = 0, bool play = true}) async {
    loaded = url;
    playing = play;
  }
  @override
  Future<void> preload(String url) async {}
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> seek(int ms) async => positionMs = ms;
  @override
  Future<void> stop() async => playing = false;
  @override
  bool get broken => false;
  @override
  Future<void> reload({int startMs = 0, bool play = true}) async {}
  @override
  Future<void> dispose() async {}
}

/// The Wi-Fi.
class _Wifi {
  late ServerSocket _door;
  final _lines = <Socket>[];
  bool down = false;
  int get port => _door.port;

  Future<void> start(int target) async {
    _door = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _door.listen((from) async {
      if (down) return from.destroy();
      final to = await Socket.connect(InternetAddress.loopbackIPv4, target);
      _lines.addAll([from, to]);
      from.listen(to.add, onError: (_) {}, onDone: to.destroy);
      to.listen(from.add, onError: (_) {}, onDone: from.destroy);
    });
  }

  void cut() {
    for (final s in _lines) {
      s.destroy();
    }
    _lines.clear();
  }

  Future<void> close() async {
    cut();
    await _door.close();
  }
}

class _QuietServer extends PartyServer {
  _QuietServer(KaraokeReservations res, PartyRules rules)
      : super(reservations: res, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => ['192.168.1.20'], random: Random(1));

  @override
  Future<void> start({int wanted = 8080}) async {}
}

void main() {
  late FakeKaraokeEngine phone; // the phone's own karaoke sound
  late FakeKaraokeEngine tvSound; // the TV's
  late _Music music;
  late _TvMusic tvMusic;
  late TvDisplayServer tv;
  FakeAudio? phoneAudio;
  late _Wifi wifi;
  late MusicCast cast;
  late KaraokeReservations queue;
  late PartyRules rules;
  late PartyServer server;
  late Directory dir;
  late List<PartySong> songs;
  final nav = GlobalKey<NavigatorState>();

  setUp(() {
    phoneAudio = null;
    HttpOverrides.global = null;
    TvLink.keepAlive = const NoKeepAlive();
    SharedPreferences.setMockInitialValues({});
    phone = FakeKaraokeEngine();
    tvSound = FakeKaraokeEngine();
    music = _Music();
    tvMusic = _TvMusic();
    queue = KaraokeReservations();
    rules = PartyRules(reservations: queue, random: Random(4))
      ..hideButtons = 0
      ..countdown = false
      ..announce = true
      ..scoreDelay = 0
      ..suggestAfter = 0
      ..keyMemory = KeyMemoryMode.off;
    server = _QuietServer(queue, rules);
    dir = Directory.systemTemp.createTempSync('rehearsal');
    PartySong make(int n, String title, String artist) => PartySong(number: n, title: title, artist: artist, path: (File('${dir.path}/$n.mid')..writeAsBytesSync(song().bytes)).path);
    songs = [make(1, 'Boom Boom', 'Venga Boys'), make(2, 'Waterloo', 'ABBA'), make(3, 'Fernando', 'ABBA')];
  });
  tearDown(() {
    server.dispose();
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows still holds a song that was being read: left in the temporary folder.
    }
  });

  /// Lets both sides live until [ok] (then a little more), or fails saying [what].
  Future<void> until(WidgetTester tester, bool Function() ok, String what) async {
    for (var i = 0; i < 120 && !ok(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull, reason: 'while waiting: $what');
    }
    expect(ok(), isTrue, reason: what);
  }

  Future<void> live(WidgetTester tester, [int rounds = 10]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  bool seen(String key) => find.byKey(Key(key)).evaluate().isNotEmpty;
  int count(FakeKaraokeEngine e, String call) => e.calls.where((c) => c == call).length;

  /// The phone (above) and the TV (below), with the phone's music playing on the TV.
  Future<void> start(WidgetTester tester, {String? tvRoot}) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      tv = TvDisplayServer(
        copyRoot: tvRoot ?? remoteTunesRoot,
        engine: tvSound,
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        name: 'TV',
        newPin: () => '1234',
        castPlayer: tvMusic,
        pollEvery: const Duration(milliseconds: 20),
        holdFor: const Duration(seconds: 20),
      );
      wifi = _Wifi();
      await wifi.start(await tv.start(port: 0));
    });
    cast = MusicCast(
      engine: music,
      library: _Library(),
      connect: (_) => TvLink.connect('127.0.0.1', wifi.port, phoneName: 'Phone', pin: '1234', retryEvery: const Duration(milliseconds: 60), giveUpAfter: const Duration(seconds: 30)),
    );
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Column(children: [
        SizedBox(height: 600, child: MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('the list of songs')))),
        SizedBox(height: 600, child: MaterialApp(home: TvDisplayScreen(server: tv, exitable: false))),
      ]),
    ));
    await tester.runAsync(() => cast.toggle(nav.currentContext!));
    await until(tester, () => seen('tv-cast'), 'the music is on the TV');
  }

  Future<void> openParty(WidgetTester tester) async {
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => PartyStageScreen(
        engine: phone,
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        reservations: queue,
        rules: rules,
        server: server,
        songs: songs,
        afterScore: const Duration(seconds: 2),
        announceFor: const Duration(seconds: 1),
        playScore: () async {},
        playCheer: (_) async {},
        speak: (_) async {},
        bgvList: () => const [],
        linkedTv: cast.karaokeEngine,
        connectTv: (_) async => cast.karaokeEngine(),
        makeAudio: (path, file) => phoneAudio = FakeAudio(path, file),
      ),
    )));
    await until(tester, () => seen('tv-party-select'), 'the TV asks to select a song');
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {
      cast.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await wifi.close();
      await tv.stop();
    });
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('the whole evening: music, party, two singers, the Wi-Fi breaks, the score, home again', (tester) async {
    await start(tester);
    expect(music.silent, isTrue);
    await openParty(tester);
    expect(seen('tv-cast'), isFalse, reason: 'the music does not hide the party');
    expect(tvMusic.playing, isFalse);
    expect(music.state.isPlaying, isFalse);

    // Two songs: the first is announced, then sung on the TV and only there.
    queue
      ..reserve(songs[0].path, by: 'Ana')
      ..reserve(songs[1].path, by: 'Ben');
    await until(tester, () => seen('tv-party-next'), 'Next up is on the TV');
    await until(tester, () => seen('tv-two-rows'), 'the words are on the TV');
    expect(count(tvSound, 'play'), 1);
    expect(count(phone, 'play'), 0);
    await until(tester, () => seen('tv-song-next'), 'who waits is on the TV');

    // The Wi-Fi breaks in the middle and comes back: the song plays on and does not start over.
    tvSound.tick = 200;
    await live(tester);
    wifi
      ..down = true
      ..cut();
    await until(tester, () => seen('tv-away'), 'the TV looks for the phone');
    expect(tvSound.playing, isTrue);
    expect(seen('tv-two-rows'), isTrue);
    wifi.down = false;
    await until(tester, () => !seen('tv-away'), 'the phone is back');
    await live(tester);
    expect(count(tvSound, 'load'), 1, reason: 'the song did not start over');
    expect(count(phone, 'play'), 0);
    expect(rules.singerNow, 'Ana');

    // It ends: the score, then the second song by itself.
    tvSound
      ..done = true
      ..playing = false;
    await until(tester, () => seen('party-score') && seen('tv-party'), 'the score is on the TV');
    tvSound.done = false;
    await until(tester, () => rules.singerNow == 'Ben' && count(tvSound, 'play') == 2, 'the second song is sung');
    await until(tester, () => seen('tv-two-rows'), 'with its words');
    expect(tv.display.songTitle, 'Waterloo');

    // Stop, with nothing waiting: the TV asks for a song again.
    await tester.runAsync(() => server.hostControl!.stop());
    await until(tester, () => seen('tv-party-select'), 'the TV asks for a song');

    // Leaving: the TV is at home, still linked, and the music can go on there.
    nav.currentState!.pop();
    await until(tester, () => tv.display.party == null && tv.display.file == null, 'the party let the TV go');
    expect(cast.tv, isNotNull);
    expect(tv.display.phone, 'Phone');
    await tester.runAsync(music.play);
    await until(tester, () => seen('tv-cast') && tvMusic.playing, 'the music goes on');
    await end(tester);
  });

  for (final own in [false, true]) {
    testWidgets(own ? 'an MP3 the TV has a copy of (same name and size) is played from the TV\'s own file' : 'an MP3 on the TV: fetched from the phone, its words over the TV\'s background; at its end, no score, the next song', (tester) async {
      final file = File('${dir.path}/Don McLean - Vincent.mp3')..writeAsStringSync('the sound');
      final tvRoot = Directory.systemTemp.createTempSync('tvroot');
      addTearDown(() => tvRoot.deleteSync(recursive: true));
      if (own) File('${tvRoot.path}/MP3s/Folk/Don McLean - Vincent.mp3').createSync(recursive: true);
      if (own) File('${tvRoot.path}/MP3s/Folk/Don McLean - Vincent.mp3').writeAsStringSync('the sound');
      server.mp3 = PartyMp3Play(
        list: () => PartyMp3s.of(folder: dir.path),
        findWords: (title, artist) async => const RemoteLyrics(found: true, synced: '[00:01.00]Starry, starry night'),
      );
      await start(tester, tvRoot: tvRoot.path.replaceAll('\\', '/'));
      await openParty(tester);
      // (The phone's music was on the TV's player before the party.)
      tvMusic.loaded = null;
      final listed = server.mp3!.list().songs.single.path;
      expect(listed.replaceAll('\\', '/'), file.path.replaceAll('\\', '/'));
      // The TV says which MP3s it has: the guests' page marks this one as on the TV (or on the phone).
      server.mp3!.refreshTv();
      await live(tester, 15);
      expect(server.mp3!.sourceOf(listed), own ? Mp3Source.tv : Mp3Source.phone);
      queue
        ..reserve(listed, by: 'Ana')
        ..reserve(songs[1].path, by: 'Ben');
      await until(tester, () => tvMusic.loaded != null, 'the TV plays the MP3');
      if (own) {
        expect(tvMusic.loaded, startsWith('file:'));
        expect(tvMusic.loaded, contains('Folk'));
      } else {
        expect(tvMusic.loaded, startsWith('http://'));
      }
      expect(rules.singerNow, isNull, reason: 'not a song that is scored');
      tvMusic
        ..positionMs = 2000
        ..playing = true;
      await until(tester, () => seen('tv-two-rows'), 'its words on the TV');
      // It plays a moment (the TV looks five times a second), and the phone's music does not come back over it.
      final playing = tvMusic.loaded;
      await live(tester, 20);
      expect(tvMusic.loaded, playing);
      tvMusic
        ..completed = true
        ..playing = false;
      await until(tester, () => rules.singerNow == 'Ben', 'the next song comes');
      expect(rules.lastResult, isNull, reason: 'no score for the MP3');
      nav.currentState!.pop();
      await live(tester);
      await end(tester);
    });
  }

  testWidgets('the TV is switched off in the middle of an MP3: it plays on from the phone, from where it was, as an MP3', (tester) async {
    final file = File('${dir.path}/Don McLean - Vincent.mp3')..writeAsStringSync('the sound');
    server.mp3 = PartyMp3Play(list: () => PartyMp3s.of(folder: dir.path), findWords: (_, __) async => const RemoteLyrics(found: false));
    await start(tester);
    await openParty(tester);
    tvMusic.loaded = null;
    queue.reserve(server.mp3!.list().songs.single.path, by: 'Ana');
    await until(tester, () => tvMusic.loaded != null, 'the TV plays the MP3');
    tvMusic
      ..positionMs = 42000
      ..playing = true;
    await live(tester, 15);
    await tester.runAsync(tv.disconnect);
    await until(tester, () => phoneAudio != null, 'the phone plays it on');
    expect(phoneAudio!.file.replaceAll('\\', '/'), file.path.replaceAll('\\', '/'), reason: 'the file, not a YouTube video');
    expect(phoneAudio!.startedAt, 42);
    expect(tv.display.mp3Lines, isNull, reason: 'the TV lets the MP3 go with the phone');
    nav.currentState!.pop();
    await live(tester);
    await end(tester);
  });

  testWidgets('the TV is switched off in the middle of a song: the phone sings on, and the next song too', (tester) async {
    await start(tester);
    await openParty(tester);
    queue
      ..reserve(songs[0].path, by: 'Ana')
      ..reserve(songs[1].path, by: 'Ben');
    await until(tester, () => seen('tv-two-rows'), 'it is sung on the TV');
    tvSound.tick = 100;
    await live(tester);
    await tester.runAsync(tv.disconnect);
    await until(tester, () => count(phone, 'play') == 1, 'the phone sings on');
    expect(phone.calls, contains('seek 100'));
    expect(rules.singerNow, 'Ana');
    expect(seen('tv-waiting'), isTrue);
    phone
      ..done = true
      ..playing = false;
    await until(tester, () => seen('party-result') || rules.singerNow == null, 'it ends there');
    phone.done = false;
    await until(tester, () => rules.singerNow == 'Ben' && count(phone, 'play') == 2, 'the next one is sung on the phone');
    nav.currentState!.pop();
    await live(tester);
    await end(tester);
  });

  testWidgets('a song stopped while the Wi-Fi is broken: the next one is sung on the TV once it is back', (tester) async {
    await start(tester);
    await openParty(tester);
    queue
      ..reserve(songs[0].path, by: 'Ana')
      ..reserve(songs[1].path, by: 'Ben');
    await until(tester, () => seen('tv-two-rows'), 'it is sung on the TV');
    wifi
      ..down = true
      ..cut();
    await until(tester, () => seen('tv-away'), 'the TV looks for the phone');
    unawaited(server.hostControl!.stop());
    await live(tester, 30);
    wifi.down = false;
    await until(tester, () => !seen('tv-away'), 'the phone is back');
    await until(tester, () => rules.singerNow == 'Ben' && tv.display.songTitle == 'Waterloo' && tvSound.playing, 'the next one is sung on the TV');
    await until(tester, () => seen('tv-two-rows'), 'with its words');
    expect(count(phone, 'play'), 0);
    nav.currentState!.pop();
    await live(tester);
    await end(tester);
  });

  testWidgets('the TV is left and taken again from the host panel, and the party ends in the middle of a song', (tester) async {
    await start(tester);
    await openParty(tester);
    queue.reserve(songs[0].path, by: 'Ana');
    await until(tester, () => seen('tv-two-rows'), 'it is sung on the TV');
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-tv')));
    await until(tester, () => count(phone, 'play') == 1, 'it goes on from the phone');
    await until(tester, () => !tvSound.playing && !seen('tv-two-rows'), 'and the TV is quiet');
    // The TV again: the next song is sung there.
    await tester.tap(find.byKey(const Key('hp-tv')));
    await live(tester);
    queue.reserve(songs[2].path, by: 'Cy');
    unawaited(server.hostControl!.stop());
    await until(tester, () => rules.singerNow == 'Cy' && seen('tv-two-rows'), 'the next one is on the TV');
    expect(phone.playing, isFalse);
    nav.currentState!.pop();
    await until(tester, () => tv.display.file == null && !tvSound.playing, 'the TV is free and quiet');
    await end(tester);
  });
}
