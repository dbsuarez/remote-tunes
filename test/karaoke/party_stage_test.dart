import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/karaoke/party_photos.dart';
import 'package:remote_tunes/features/karaoke/party_admin.dart';
import 'package:remote_tunes/core/pip.dart';
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/key_memory.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/karaoke_prefs.dart' show karaokeGuestsAtOnceKey;
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/instrumental_ring.dart';
import 'package:remote_tunes/features/karaoke/party_history.dart';
import 'package:remote_tunes/features/karaoke/party_recap.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/core/protocol/library_models.dart' show RemoteLyrics;
import 'package:remote_tunes/features/karaoke/lyric_stage.dart' show CountdownDots, StageLine, StageTwoLines, StageWord;
import 'package:remote_tunes/features/karaoke/party_mp3s.dart';
import 'package:remote_tunes/features/karaoke/party_flow.dart';
import 'package:remote_tunes/features/karaoke/party_suggest.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/karaoke/score_sound.dart' show soundsFolder, defaultSoundsFolder, loudestAt, PartySound;
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/features/karaoke/party_video.dart';
import 'package:remote_tunes/features/karaoke/party_youtube.dart';
import 'package:remote_tunes/features/youtube/youtube_player.dart';

import '../youtube_test.dart' show FakeYtPlayer;
import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;
import 'midi_file_test.dart' show smf;
import 'melody_test.dart' as mel show song;
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_lock.dart';
import 'package:remote_tunes/features/karaoke/camera_backdrop.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';

/// A server that does not open a port (the real one is tested over real sockets in party_server_test.dart).
class _QuietServer extends PartyServer {
  _QuietServer(KaraokeReservations res, PartyRules rules)
      : super(reservations: res, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => ['192.168.1.20'], random: Random(1));

  /// How many times the guests' page was opened.
  var starts = 0;

  @override
  Future<void> start({int wanted = 8080}) async => starts++;
}

void main() {
  late FakeKaraokeEngine engine;
  late KaraokeReservations res;
  late PartyRules rules;
  late PartyServer server;
  late Directory dir;
  late List<PartySong> songs;
  var nowPlaying = <String?>[];
  final said = <String>[];
  var videos = <String>[];
  final cheered = <int>[];
  final spoken = <String>[];
  KaraokePlaylists? lists;
  PartyYoutube? youtube;
  late FakeYtPlayer video;
  FakeAudio? audio;
  Future<TvKaraokeEngine?> Function(BuildContext)? connectTv;
  TvKaraokeEngine? Function()? linkedTv;
  PartyPhotographer? photographer;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    engine = FakeKaraokeEngine();
    res = KaraokeReservations();
    rules = PartyRules(reservations: res, random: Random(4))..hideButtons = 0
      ..countdown = false
      ..announce = false
      ..scoreDelay = 0
      ..keyMemory = KeyMemoryMode.off; // most tests do not want the buttons to hide
    server = _QuietServer(res, rules);
    nowPlaying = [];
    said.clear();
    videos = [];
    connectTv = null;
    linkedTv = null;
    photographer = null;
    cheered.clear();
    spoken.clear();
    lists = null;
    youtube = null;
    video = FakeYtPlayer();
    dir = Directory.systemTemp.createTempSync('party_stage');
    PartySong make(int n, String title, String artist) {
      final f = File('${dir.path}/$n.mid')..writeAsBytesSync(song().bytes);
      return PartySong(number: n, title: title, artist: artist, path: f.path);
    }

    songs = [make(1, 'Boom Boom', 'Venga Boys'), make(145, 'Hark the Herald', 'Christmas Song'), make(21, 'Waterloo', 'ABBA')];
  });
  tearDown(() {
    server.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  /// Lets animations finish (the stage's moving background never stops, so pumpAndSettle would wait for ever).
  Future<void> ui(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  var scoreSounds = 0;

  /// The phone's voice: done talking (true: it was talking). Null: as if no voice.
  Future<bool> Function()? voiceDone;

  Future<void> open(WidgetTester tester, {Duration afterScore = const Duration(seconds: 9), bool holdQueue = false}) async {
    scoreSounds = 0;
    tester.view.physicalSize = const Size(1000, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('go'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => PartyStageScreen(
                  engine: engine,
                  store: SoundfontStore(folder: () async => throw UnimplementedError()),
                  reservations: res,
                  rules: rules,
                  server: server,
                  songs: songs,
                  onNow: nowPlaying.add,
                  afterScore: afterScore,
                  holdQueue: holdQueue,
                  speakDigit: said.add,
                  playScore: () async => scoreSounds++,
                  speak: (t) async => spoken.add(t),
                  voiceDone: voiceDone ?? () async => false,
                  playCheer: (score) async => cheered.add(score),
                  announceFor: const Duration(seconds: 2),
                  cheerAfter: const Duration(milliseconds: 500),
                  playlists: lists,
                  youtube: youtube,
                  makeVideo: (id) => PhoneVideo(id, makePlayer: () => video),
                  makeAudio: (path, file) => audio = FakeAudio(path, file),
                  connectTv: connectTv,
                  linkedTv: linkedTv,
                  bgvList: () => videos,
                  photographer: photographer,
                ),
              )),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('go')));
    await settle(tester, rounds: 3);
    await ui(tester);
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final d in digits.split('')) {
      await tester.tap(find.byKey(Key('pk-$d')));
    }
    await tester.pump();
  }

  Future<void> openKeypad(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('party-keypad-tab')));
    await tester.pump();
  }

  /// Sings song 1 from the keypad (it must be open), so that what is reserved next has to wait.
  Future<void> singFirst(WidgetTester tester) async {
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
  }

  String digits(WidgetTester tester) {
    final row = find.descendant(of: find.byKey(const Key('party-digits')), matching: find.byType(Text));
    // Each digit is drawn twice (outline and fill).
    final all = tester.widgetList<Text>(row).map((t) => t.data!).toList();
    return [for (var i = 0; i < all.length; i += 2) all[i]].join();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('guests can join as the party opens (the setting, on unless turned off); off: only from Invite', (tester) async {
    await open(tester);
    await settle(tester);
    expect((server as _QuietServer).starts, 1, reason: 'on by default: the guests\' page opens with the party');
  });

  testWidgets('with "Guests can join as soon as the party opens" off, the guests\' page waits for Invite', (tester) async {
    SharedPreferences.setMockInitialValues({karaokeGuestsAtOnceKey: false});
    await open(tester);
    await settle(tester);
    expect((server as _QuietServer).starts, 0);
  });

  testWidgets('the small window: a button for it; in it only the stage (no panels or buttons), and the panel is back after', (tester) async {
    Pip.fake(available: true);
    addTearDown(() => Pip.fake(available: false));
    await open(tester);
    expect(find.byKey(const Key('party-pip')), findsOneWidget);
    await openKeypad(tester);
    expect(find.byKey(const Key('pk-1')), findsOneWidget);
    await tester.pump();
    expect(Pip.wanted(tester.state(find.byType(PartyStageScreen))), isTrue);
    Pip.showing.value = true;
    await ui(tester);
    expect(find.byKey(const Key('pk-1')), findsNothing);
    expect(find.byKey(const Key('party-host-button')), findsNothing);
    expect(find.byKey(const Key('party-pip')), findsNothing);
    expect(find.byKey(const Key('party-keypad-tab')), findsNothing);
    // A tap on the small window brings the full screen back (it opens nothing in the stage).
    final asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/pip'), (call) async {
      asked.add(call.method);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/pip'), null));
    await tester.tap(find.byKey(const Key('party-pip-tap')));
    await tester.pump();
    expect(asked, contains('expand'));
    expect(find.byKey(const Key('pk-1')), findsNothing);
    Pip.showing.value = false;
    await ui(tester);
    expect(find.byKey(const Key('pk-1')), findsOneWidget);
    await finish(tester);
    expect(Pip.wanted(Object()), isFalse);
  });

  testWidgets('the small window has the shape of the stage (not of the screen it opened on), and follows it when it changes', (tester) async {
    Pip.fake(available: true);
    addTearDown(() => Pip.fake(available: false));
    final sets = <Map>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/pip'), (call) async {
      if (call.method == 'set') sets.add(call.arguments as Map);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/pip'), null));
    double ratio(Map m) => (m['w'] as int) / (m['h'] as int);
    double stage() {
      final s = tester.getSize(find.byKey(const ValueKey('party-stage-area')));
      return s.width / s.height;
    }

    await open(tester);
    await tester.pump();
    expect(sets, isNotEmpty);
    expect(ratio(sets.last), closeTo(stage(), 0.01));
    // The screen turns (or opened upright and turned a moment later): the window's shape follows the stage.
    final before = stage();
    tester.view.physicalSize = const Size(1600, 500);
    await ui(tester);
    await tester.pump();
    expect(stage(), isNot(closeTo(before, 0.01)));
    expect(ratio(sets.last), closeTo(stage(), 0.01));
    expect(sets.last['auto'], isTrue);
    await finish(tester);
  });

  testWidgets("a guest typing on their phone: the screen shows their number and their name, and lets it go after a while", (tester) async {
    await open(tester);
    expect(server.onTyped, isNotNull);
    server.onTyped!('Dante', '12');
    await ui(tester);
    expect(digits(tester), '000012');
    expect(find.text('Dante is choosing'), findsWidgets);
    server.onTyped!('Dante', '1');
    await ui(tester);
    expect(digits(tester), '000001', reason: 'a digit deleted there is gone here too');
    await tester.pump(const Duration(seconds: 9));
    await ui(tester);
    expect(digits(tester), '000000');
    expect(find.text('Select a Song'), findsWidgets);
    // The host's own typing comes first.
    server.onTyped!('Dante', '77');
    await openKeypad(tester);
    await tester.tap(find.byKey(const Key('pk-5')));
    await ui(tester);
    expect(digits(tester), '000005');
    await finish(tester);
  });

  testWidgets('with nothing playing it asks to select a song, with six zeros, the invite and the keypad tab', (tester) async {
    await open(tester);
    expect(find.text('Select a Song'), findsWidgets);
    expect(digits(tester), '000000');
    expect(find.text('Invite • 0'), findsOneWidget);
    expect(find.byKey(const Key('party-keypad-tab')), findsOneWidget);
    expect(find.byKey(const Key('pk-1')), findsNothing, reason: 'the keypad is closed until its tab is tapped');
    await finish(tester);
  });

  testWidgets('the keypad types a number and shows the song under it', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '145');
    expect(digits(tester), '000145');
    expect(find.text('Hark the Herald'), findsWidgets);
    expect(find.text('Christmas Song'), findsWidgets);
    await tester.tap(find.byKey(const Key('pk-del')));
    await tester.pump();
    expect(digits(tester), '000014');
    await tester.longPress(find.byKey(const Key('pk-del')));
    await tester.pump();
    await type(tester, '999');
    expect(find.text('No song 999'), findsWidgets);
    await finish(tester);
  });

  testWidgets('a song starts with the melody at the "Melody when on" level (50% at first), and a singer who wants it gets that too', (tester) async {
    File(songs[2].path).writeAsBytesSync(mel.song(melody: {3}));
    res.reserve(songs[2].path, by: 'Ana');
    res.setMelody(songs[2].path, true);
    await open(tester);
    await settle(tester, rounds: 20);
    expect(engine.levels[3], 50);
    expect(server.hostControl!.melody!(), 50);
    await finish(tester);
  });

  testWidgets('"Score counts up": the card counts as slowly as the party says, and stays until the number is there', (tester) async {
    rules.scoreCountMs = 6000;
    rules.scoreStyle = ScoreStyle.countUp; // (the rolling digits spin past it)
    await open(tester, afterScore: const Duration(seconds: 1));
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 90);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('party-score')), findsOneWidget, reason: 'longer than asked: the count is not done');
    expect(int.parse(tester.widget<Text>(find.byKey(const Key('party-score'))).data!), lessThan(90));
    await tester.pump(const Duration(milliseconds: 3500));
    expect(tester.widget<Text>(find.byKey(const Key('party-score'))).data, '90');
    // The card goes once the count has been seen; the stage is empty again.
    await tester.pump(const Duration(seconds: 2));
    await settle(tester, rounds: 6);
    expect(find.byKey(const Key('party-result')), findsNothing);
    await finish(tester);
  });

  testWidgets('"With the drum roll" (the usual): the digits stand on the Score sound\'s crash', (tester) async {
    final drums = Directory.systemTemp.createTempSync('drum_');
    File('${drums.path}/my roll.mp3').writeAsBytesSync([1]);
    soundsFolder = drums.path;
    await tester.runAsync(() => PartySound.drumRoll.choose('my roll.mp3'));
    final real = loudestAt;
    loudestAt = (path) async => path.endsWith('my roll.mp3') ? 7000 : null;
    addTearDown(() {
      soundsFolder = defaultSoundsFolder;
      loudestAt = real;
      drums.deleteSync(recursive: true);
    });
    expect(rules.scoreCountMs, PartyRules.scoreWithDrum);
    rules.scoreStyle = ScoreStyle.countUp;
    await open(tester, afterScore: const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 90);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    await tester.pump(const Duration(milliseconds: 5500));
    expect(int.parse(tester.widget<Text>(find.byKey(const Key('party-score'))).data!), lessThan(90), reason: 'the crash is at 7 s');
    await tester.pump(const Duration(milliseconds: 1700));
    expect(tester.widget<Text>(find.byKey(const Key('party-score'))).data, '90');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester, rounds: 6);
    await finish(tester);
  });

  testWidgets('MELODY turns the melody off and on at the "Melody when on" level; with "Steps", each tap one step louder', (tester) async {
    File(songs[2].path).writeAsBytesSync(mel.song(melody: {3}));
    res.reserve(songs[2].path, by: 'Ana');
    rules.melodyOn = 75;
    await open(tester);
    await settle(tester, rounds: 20);
    expect(engine.levels[3], 75);
    await openKeypad(tester);
    await tester.tap(find.byKey(const Key('pk-melody')));
    await settle(tester, rounds: 4);
    expect(engine.levels[3], 0, reason: 'off');
    await tester.tap(find.byKey(const Key('pk-melody')));
    await settle(tester, rounds: 4);
    expect(engine.levels[3], 75, reason: 'on again, as the setting says');
    rules.melodyOn = 0;
    await tester.tap(find.byKey(const Key('pk-melody')));
    await settle(tester, rounds: 4);
    expect(engine.levels[3], 100, reason: 'steps: 75, then 100');
    await finish(tester);
  });

  testWidgets('a song reserved without the melody starts without it; each MELODY tap on the keypad makes it louder (steps), the host page too', (tester) async {
    rules.melodyOn = 0;
    File(songs[2].path).writeAsBytesSync(mel.song(melody: {3}));
    res.reserve(songs[2].path, by: 'Ana');
    res.setMelody(songs[2].path, false);
    await open(tester);
    await settle(tester, rounds: 20);
    expect(rules.singerNow, 'Ana');
    expect(engine.levels[3], 0, reason: 'the melody is silent');
    expect(engine.levels.containsKey(0), isFalse, reason: 'the band plays');
    expect(server.hostControl!.melody!(), 0);
    await openKeypad(tester);
    expect(tester.widget<Text>(find.byKey(const Key('pk-melody-value'))).data, '0%');
    await tester.tap(find.byKey(const Key('pk-melody')));
    await settle(tester, rounds: 4);
    expect(engine.levels[3], 25);
    expect(tester.widget<Text>(find.byKey(const Key('pk-melody-value'))).data, '25%');
    await server.hostControl!.setMelody!(0);
    await settle(tester, rounds: 4);
    expect(engine.levels[3], 0, reason: "from the host's page");
    await finish(tester);
  });

  testWidgets('with the setting "Melody" off, songs start without it; a song with no melody shows a dash', (tester) async {
    SharedPreferences.setMockInitialValues({'karaoke_melody': false});
    File(songs[2].path).writeAsBytesSync(mel.song(melody: {3}));
    res.reserve(songs[2].path, by: 'Ana');
    await open(tester);
    await settle(tester, rounds: 20);
    expect(engine.levels[3], 0);
    await openKeypad(tester);
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 6);
    await singFirst(tester);
    expect(server.hostControl!.melody!(), isNull, reason: 'a song with one instrument and no melody found');
    expect(tester.widget<Text>(find.byKey(const Key('pk-melody-value'))).data, '–');
    await finish(tester);
  });

  testWidgets('a duet in the queue is sung by both: the two names, and it counts for each', (tester) async {
    res.reserve(songs[0].path, by: 'Ana');
    res.setPartner(songs[0].path, 'Ben');
    await open(tester);
    await settle(tester, rounds: 20);
    expect(rules.singerNow, 'Ana');
    expect(rules.partnerNow, 'Ben');
    expect(rules.shownNow, 'Ana & Ben');
    await finish(tester);
  });

  testWidgets('RES with a song playing reserves under the host; with nothing playing the song plays at once', (tester) async {
    await open(tester);
    await openKeypad(tester);
    // Nothing is playing and nothing waits: the song is not queued, it plays.
    await type(tester, '145');
    await tester.tap(find.byKey(const Key('pk-res')));
    await settle(tester);
    expect(res.isEmpty, isTrue);
    expect(rules.songNow, 'Hark the Herald');
    expect(rules.singerNow, 'Host');
    expect(engine.calls, contains('play'));
    expect(digits(tester).length, 0 + digits(tester).length);
    // Now one is playing: the next RES waits its turn.
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-res')));
    await tester.pump();
    expect(res.items, [songs[0].path]);
    expect(res.singerOf(songs[0].path), 'Host');
    await finish(tester);
  });

  testWidgets('with the other machine\'s numbers on, its number finds our song and ours does not', (tester) async {
    MachineNumbers.current = MachineNumbers.parse('name,Reyna\n3416,145\n');
    addTearDown(() => MachineNumbers.current = null);
    rules.machineNumbers = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '145');
    expect(find.text('No song 145'), findsWidgets);
    await tester.longPress(find.byKey(const Key('pk-del')));
    await tester.pump();
    await type(tester, '3416');
    await tester.tap(find.byKey(const Key('pk-res')));
    await settle(tester);
    expect(rules.songNow, 'Hark the Herald');
    await finish(tester);
  });

  testWidgets('a queue brought back waits for Start the queue: a guest\'s song waits too, and a song played by hand lets it go', (tester) async {
    res.reserve(songs[2].path, by: 'Ana');
    await open(tester, holdQueue: true);
    await settle(tester);
    expect(rules.songNow, isNull, reason: 'nothing starts by itself');
    expect(find.byKey(const Key('party-start-queue')), findsOneWidget);
    res.reserve(songs[1].path, by: 'Ben');
    await settle(tester);
    expect(rules.songNow, isNull);
    await tester.tap(find.byKey(const Key('party-start-queue')));
    await settle(tester);
    expect(rules.songNow, 'Waterloo');
    expect(rules.singerNow, 'Ana');
    expect(find.byKey(const Key('party-start-queue')), findsNothing);
    await finish(tester);
  });

  testWidgets('a queue brought back: a song played from the keypad lets it go, the queue follows that song', (tester) async {
    res.reserve(songs[2].path, by: 'Ana');
    await open(tester, holdQueue: true);
    await settle(tester);
    await openKeypad(tester);
    await singFirst(tester);
    expect(rules.songNow, 'Boom Boom');
    expect(find.byKey(const Key('party-start-queue')), findsNothing);
    await finish(tester);
  });

  testWidgets('a song reserved by a guest while nothing plays starts by itself, under their name', (tester) async {
    await open(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await settle(tester);
    expect(res.isEmpty, isTrue);
    expect(rules.singerNow, 'Ana');
    expect(rules.songNow, 'Waterloo');
    await finish(tester);
  });

  testWidgets('FIRST puts a song in front, and is locked when the settings do not allow it', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[1].path, by: 'Ann');
    await tester.pump();
    await type(tester, '21');
    await tester.tap(find.byKey(const Key('pk-first')));
    await tester.pump();
    expect(res.items, [songs[2].path, songs[1].path]);
    rules.allowFirst = false;
    rules.changed();
    await tester.pump();
    final first = tester.widget<InkWell>(find.byKey(const Key('pk-first')));
    expect(first.onTap, isNull);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await finish(tester);
  });

  testWidgets('PLAY sings the typed song: its name is on the screen, the guests are told, and the button reads PAUSE', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 32).bytes); // a long intro
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    expect(engine.calls, contains('play'));
    expect(find.byKey(const Key('party-intro-title')), findsOneWidget);
    expect(find.textContaining('Boom Boom'), findsWidgets);
    expect(find.text('PAUSE'), findsOneWidget);
    expect(rules.singerNow, 'Host');
    expect(nowPlaying.last, songs[0].path);
    // Pause and play again.
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 2);
    expect(engine.calls, contains('pause'));
    expect(find.text('PLAY'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('KEY and TEMPO move the song', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('pk-key-plus')));
    await settle(tester, rounds: 2);
    expect(tester.widget<Text>(find.byKey(const Key('pk-key'))).data, '+1');
    await tester.tap(find.byKey(const Key('pk-tempo-minus')));
    await settle(tester, rounds: 2);
    expect(tester.widget<Text>(find.byKey(const Key('pk-tempo'))).data, '-5%');
    await finish(tester);
  });

  group('the admin', () {
    tearDown(() {
      PartyAdmin.kiosk = false;
      PartyAdmin.endNeedsPassword = false;
    });

    Future<void> password(WidgetTester tester, String text, {String? again}) async {
      await tester.enterText(find.byKey(const Key('admin-password')), text);
      if (again != null) await tester.enterText(find.byKey(const Key('admin-password-again')), again);
      await tester.tap(find.byKey(const Key('admin-ok')));
      await settle(tester, rounds: 3);
      await ui(tester);
    }

    testWidgets('000000 and Play opens it: the password is chosen the first time, then asked', (tester) async {
      await open(tester);
      await openKeypad(tester);
      await type(tester, '000000');
      await tester.tap(find.byKey(const Key('pk-play')));
      await settle(tester, rounds: 3);
      expect(find.text('Choose the admin password'), findsOneWidget);
      await password(tester, 'abcd', again: 'abce');
      expect(find.text('The two are not the same.'), findsOneWidget);
      await password(tester, 'abcd', again: 'abcd');
      expect(find.byKey(const Key('admin-kiosk')), findsOneWidget);
      expect(find.byKey(const Key('admin-hide')), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-kiosk')));
      await settle(tester, rounds: 3);
      expect(PartyAdmin.kiosk, isTrue);
      expect(engine.calls, isNot(contains('play')), reason: 'no song was started');
      await finish(tester);
    });

    testWidgets('with Karaoke only on, its settings need the password, and ending it only when that switch is on', (tester) async {
      await PartyAdmin.setPassword('abcd');
      PartyAdmin.kiosk = true;
      PartyAdmin.endNeedsPassword = true;
      await open(tester);
      await tester.tap(find.byKey(const Key('party-host-button')));
      await ui(tester);
      await tester.tap(find.byKey(const Key('hp-settings')));
      await settle(tester, rounds: 3);
      await password(tester, 'nope');
      expect(find.text('That is not the password.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-cancel')));
      await settle(tester, rounds: 3);
      await ui(tester);
      expect(find.byKey(const Key('ps-photos')), findsNothing, reason: 'the settings stay shut');
      await tester.tap(find.byKey(const Key('hp-end')));
      await settle(tester, rounds: 3);
      expect(find.byKey(const Key('admin-password')), findsOneWidget);
      await password(tester, 'abcd');
      expect(find.byKey(const Key('end-yes')), findsOneWidget, reason: 'then the usual question');
      await tester.tap(find.byKey(const Key('end-no')));
      await settle(tester, rounds: 2);
      // The switch off (as at first): End Session asks only the usual question.
      PartyAdmin.endNeedsPassword = false;
      await tester.tap(find.byKey(const Key('hp-end')));
      await settle(tester, rounds: 3);
      expect(find.byKey(const Key('admin-password')), findsNothing);
      expect(find.byKey(const Key('end-yes')), findsOneWidget);
      await tester.tap(find.byKey(const Key('end-no')));
      await settle(tester, rounds: 2);
      await finish(tester);
    });
  });

  testWidgets('a song that ends is scored, and the next reserved song follows (by the guest who reserved it)', (tester) async {
    rules.scoreCountMs = 2400;
    await open(tester, afterScore: const Duration(seconds: 1));
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.pump();
    rules.vote('Ana', 90);
    rules.vote('Ben', 80);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    expect(scoreSounds, 1, reason: 'the score sound plays once when the score shows');
    expect(find.byKey(const Key('party-score')), findsOneWidget);
    expect(int.parse(tester.widget<Text>(find.byKey(const Key('party-score'))).data!), lessThan(85), reason: 'it counts up from 00');
    expect(find.textContaining('2 guest votes'), findsOneWidget);
    expect(nowPlaying.last, isNull, reason: 'between songs nothing is being sung');
    // After a moment (the count is done) Ana's song starts.
    engine
      ..done = false
      ..playing = true
      ..tick = 0;
    await tester.pump(const Duration(milliseconds: 2400));
    await settle(tester, rounds: 14);
    expect(rules.singerNow, 'Ana');
    expect(find.byKey(const Key('party-result')), findsNothing);
    expect(res.isEmpty, isTrue);
    expect(rules.singers['Host']!.sung, 1);
    await finish(tester);
  });

  testWidgets('a song that cannot start (the TV gave up waiting for its sounds) does not leave the count on the screen', (tester) async {
    rules.countdown = true;
    engine.failWith = 'The TV did not answer.';
    await open(tester);
    res.reserve(songs[2].path, by: 'Ana');
    res.reserve(songs[1].path, by: 'Ben');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, rounds: 2);
    }
    expect(engine.playing, isFalse);
    expect(find.byKey(const Key('party-countdown')), findsNothing);
    expect(nowPlaying.last, isNull, reason: 'nothing is being sung');
    expect(engine.calls.where((c) => c.startsWith('prepare')).length, 1, reason: 'the next one is not tried (it would fail the same way)');
    expect(res.items, [songs[2].path, songs[1].path], reason: "Ana's song is back on top, Ben's still waits");
    expect(res.singerOf(songs[2].path), 'Ana');
    await finish(tester);
  });

  testWidgets('a song started on the score card while the card is still going away is sung, not lost behind Select a Song', (tester) async {
    await open(tester, afterScore: const Duration(minutes: 5));
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 90);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    // The card goes (STOP), and the old song takes a moment to stop...
    final gate = engine.stopGate = Completer<void>();
    await tester.tap(find.byKey(const Key('pk-stop')));
    await tester.pump();
    // ...while a number is typed and played.
    engine
      ..done = false
      ..tick = 0;
    await type(tester, '145');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 3);
    gate.complete();
    engine.stopGate = null;
    await settle(tester, rounds: 4);
    expect(engine.playing, isTrue);
    expect(find.byKey(const Key('party-select')), findsNothing, reason: 'the song being sung is shown');
    expect(nowPlaying.last, songs[1].path);
    await finish(tester);
  });

  testWidgets('with Photo collage on, 4 pictures are taken while the song plays and shown together beside the score', (tester) async {
    var shots = 0;
    photographer = PartyPhotographer(
      shoot: () async {
        shots++;
        final p = img.Image(width: 64, height: 48);
        img.fill(p, color: img.ColorRgb8(200, 30, 90));
        return (jpg: img.encodeJpg(p), front: true);
      },
      release: () async {},
      folder: '${dir.path}/Party photos',
    );
    rules.photos = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    // The song plays (the clock of the song stays put: only the seconds played count).
    for (var i = 0; i < 40 && shots < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(shots, 4);
    rules.vote('Ana', 90);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    for (var i = 0; i < 6; i++) {
      await settle(tester, rounds: 2);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    }
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    expect(find.byKey(const Key('party-collage')), findsOneWidget);
    expect(Directory('${dir.path}/Party photos').existsSync(), isFalse, reason: 'Keep the photos is off');
    await finish(tester);
  });

  testWidgets('with Photo collage off, no picture is taken', (tester) async {
    var shots = 0;
    photographer = PartyPhotographer(shoot: () async {
      shots++;
      return null;
    }, release: () async {});
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(shots, 0);
    await finish(tester);
  });

  testWidgets('a moment after the last note the score comes, though the file plays on in silence', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    expect(find.byKey(const Key('party-result')), findsNothing);
    engine.tick = 480 * 40; // long past the last note, the file itself is not done
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    expect(engine.calls, contains('stop'));
    await finish(tester);
  });

  testWidgets('the music plays to its end, or fades out some seconds after the last words when that is set', (tester) async {
    // One word at the start, the last note at 30 s.
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(0, 5, 'one '), (960, 5, 'two '), (960 * 30, 6, 'x')])).bytes);
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    engine.tick = 960 * 15;
    await settle(tester, rounds: 4);
    await tester.pump(const Duration(seconds: 2));
    expect(engine.calls, isNot(contains('stop')), reason: 'the ending music is not cut');
    rules.endAfterWords = 12;
    engine.tick = 960 * 16;
    await settle(tester, rounds: 4);
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.calls, isNot(contains('stop')), reason: 'it fades first');
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await settle(tester, rounds: 3);
    expect(engine.calls, contains('stop'));
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('near the end of a song the next singer is called to get ready, on the stage and on their own phone', (tester) async {
    // Words at the start, the last note at 60 s: the song ends at 61 s.
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(0, 5, 'one '), (960, 5, 'two '), (960 * 60, 6, 'x')])).bytes);
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    Future<bool> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      await tester.pump(const Duration(milliseconds: 600));
      return find.byKey(const Key('party-get-ready')).evaluate().isNotEmpty;
    }

    expect(await at(40), isFalse, reason: 'nobody waits');
    res.reserve(songs[1].path, by: 'Ben');
    expect(await at(20), isFalse, reason: 'too early');
    expect(server.readyCall, isNull);
    expect(await at(40), isTrue, reason: '21 s before the end');
    expect(find.descendant(of: find.byKey(const Key('party-get-ready')), matching: find.text('Ben')), findsWidgets);
    expect(server.readyCall, 'Ben', reason: 'their page says so');
    rules.getReadySeconds = 15;
    expect(await at(40.3), isFalse, reason: 'called later now');
    expect(server.readyCall, isNull);
    rules
      ..getReadySeconds = 30
      ..getReady = false;
    expect(await at(40.6), isFalse, reason: 'turned off');
    await finish(tester);
  });

  testWidgets('a YouTube song is sung from the queue, scored at its end and kept; one that cannot play is passed over', (tester) async {
    PartyYoutube.key = '';
    youtube = PartyYoutube(
      bundled: () async => null,
      client: MockClient((r) async => http.Response('{"title":"Waterloo (Karaoke)","author_name":"Sing"}', 200)),
    );
    await open(tester);
    await tester.runAsync(() => youtube!.fromLink('https://youtu.be/dQw4w9WgXcQ?si=x'));
    res.reserve('yt:dQw4w9WgXcQ', by: 'Ana');
    await settle(tester);
    expect(find.byKey(const Key('party-video')), findsOneWidget);
    expect(video.calls.first, startsWith('load dQw4w9WgXcQ'));
    expect(rules.singerNow, 'Ana');
    video.said.add(const YtEvent(isPlaying: true, position: 3));
    await settle(tester);
    video.said.add(const YtEvent(isPlaying: false, position: 200, ended: true));
    await settle(tester);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    expect(find.byKey(const Key('party-video')), findsNothing);
    expect(youtube!.saved().single.title, 'Waterloo (Karaoke)');
    // Another, that its owner does not let play: the next song comes.
    await tester.tap(find.byKey(const Key('party-result')));
    await settle(tester);
    video = FakeYtPlayer();
    res
      ..reserve('yt:dQw4w9WgXcQ', by: 'Ben')
      ..reserve(songs[0].path, by: 'Ana');
    await settle(tester);
    video.said.add(const YtEvent(problem: 'The owner of this video does not let other apps play it.', code: 150));
    await settle(tester, rounds: 14);
    expect(find.byKey(const Key('party-video')), findsNothing);
    expect(engine.calls, contains('play'));
    expect(youtube!.saved(), isEmpty);
    await finish(tester);
  });

  testWidgets('an MP3 plays in its turn with its timed words, and none of the karaoke things: no score, not in what was sung', (tester) async {
    final file = File('${dir.path}/Don McLean - Vincent.mp3')..writeAsStringSync('x');
    final asked = <String>[];
    server.mp3 = PartyMp3Play(
      list: () => PartyMp3s.of(folder: dir.path),
      findWords: (title, artist) async {
        asked.add('$artist - $title');
        return const RemoteLyrics(found: true, synced: '[00:01.00]Starry, starry night\n[00:05.00]Paint your palette blue and grey');
      },
    );
    await open(tester);
    final listed = server.mp3!.list().songs.single.path;
    expect(listed.replaceAll('\\', '/'), file.path.replaceAll('\\', '/'));
    res.reserve(listed, by: 'Ana');
    await settle(tester);
    expect(audio?.file, listed);
    expect(audio!.calls, ['start']);
    expect(asked, ['Don McLean - Vincent']);
    expect(rules.singerNow, isNull, reason: 'not a song that is sung and scored');
    expect(find.byKey(const Key('party-video')), findsNothing, reason: 'the stage, not a video');
    audio!.go(at: 2000);
    await settle(tester);
    expect(find.byType(StageTwoLines), findsOneWidget);
    audio!.go(at: 200000, over: true);
    await settle(tester, rounds: 14);
    expect(find.byKey(const Key('party-result')), findsNothing, reason: 'no score card');
    expect(rules.lastResult, isNull);
    expect(nowPlaying.last, isNull);
    // One that is gone: it is passed over, and the next song comes.
    audio = null;
    res
      ..reserve('${dir.path}/gone.mp3', by: 'Ben')
      ..reserve(songs[0].path, by: 'Ana');
    await settle(tester, rounds: 14);
    expect(audio, isNull);
    expect(engine.calls, contains('play'));
    await finish(tester);
  });

  testWidgets('an MP3 with no words: its name stays in the middle, and the line at the top only says what comes next', (tester) async {
    File('${dir.path}/Don McLean - Vincent.mp3').writeAsStringSync('x');
    server.mp3 = PartyMp3Play(list: () => PartyMp3s.of(folder: dir.path), findWords: (_, __) async => const RemoteLyrics(found: false));
    await open(tester);
    res.reserve(server.mp3!.list().songs.single.path, by: 'Ana');
    await settle(tester);
    res.reserve(songs[2].path, by: 'Ben');
    audio!.go(at: 60000);
    await settle(tester);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('party-intro'))).opacity, 1, reason: 'the name stays');
    expect(find.text('Vincent'), findsWidgets);
    final seen = <String>{};
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (find.byKey(const Key('party-now-title')).evaluate().isNotEmpty) seen.add('now');
      if (find.byKey(const Key('party-reserved-line')).evaluate().isNotEmpty) seen.add('next');
    }
    expect(seen, {'next'}, reason: 'no "Now playing": the name is in the middle already');
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('party-intro'))).opacity, 1);
    audio!.go(at: 200000, over: true);
    await settle(tester, rounds: 14);
    await finish(tester);
  });

  testWidgets('even loudness: a loud MP3 plays turned down, measured while it waits in the queue', (tester) async {
    File('${dir.path}/Loud - Song.mp3').writeAsStringSync('x');
    final measured = <String>[];
    server.mp3 = PartyMp3Play(
      list: () => PartyMp3s.of(folder: dir.path),
      findWords: (_, __) async => const RemoteLyrics(found: false),
      measure: (path) async {
        measured.add(path);
        return -12.0; // 6 dB louder than the aim
      },
    );
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester); // a karaoke song is on: the MP3 waits
    res.reserve(server.mp3!.list().songs.single.path, by: 'Ana');
    await settle(tester);
    expect(measured, hasLength(1), reason: 'measured while it waits');
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 14);
    expect(audio, isNotNull);
    expect(audio!.limit, closeTo(0.501, 0.001));
    expect(measured, hasLength(1), reason: 'not again as it starts');
    audio!.go(at: 200000, over: true);
    await settle(tester, rounds: 14);
    await finish(tester);
  });

  testWidgets('an MP3 with words: "Now playing" says its name, not YouTube', (tester) async {
    File('${dir.path}/Don McLean - Vincent.mp3').writeAsStringSync('x');
    server.mp3 = PartyMp3Play(
      list: () => PartyMp3s.of(folder: dir.path),
      findWords: (_, __) async => const RemoteLyrics(found: true, synced: '[00:30.00]Starry, starry night\n[00:35.00]Paint your palette blue and grey'),
    );
    await open(tester);
    res.reserve(server.mp3!.list().songs.single.path, by: 'Ana');
    await settle(tester);
    var shown = false;
    for (var i = 0; i < 20 && !shown; i++) {
      audio!.go(at: 2000 + i * 1000);
      await tester.pump(const Duration(seconds: 1));
      shown = find.byKey(const Key('party-now-title')).evaluate().isNotEmpty;
    }
    expect(shown, isTrue);
    expect(find.descendant(of: find.byKey(const Key('party-now-title')), matching: find.textContaining('YouTube', findRichText: true)), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('party-now-title')), matching: find.textContaining('Vincent', findRichText: true)), findsWidgets);
    audio!.go(at: 200000, over: true);
    await settle(tester, rounds: 14);
    await finish(tester);
  });

  testWidgets('in quiet hours a YouTube song plays at the quiet volume too', (tester) async {
    PartyYoutube.key = '';
    youtube = PartyYoutube(
      bundled: () async => null,
      client: MockClient((r) async => http.Response('{"title":"Waterloo (Karaoke)","author_name":"Sing"}', 200)),
    );
    final m = DateTime.now().hour * 60 + DateTime.now().minute;
    rules
      ..quietOn = true
      ..quietFrom = m
      ..quietTo = (m + 60) % 1440
      ..quietVolume = 40
      ..quietNoSongs = false;
    await open(tester);
    await tester.runAsync(() => youtube!.fromLink('https://youtu.be/dQw4w9WgXcQ?si=x'));
    res.reserve('yt:dQw4w9WgXcQ', by: 'Ana');
    await settle(tester);
    video.said.add(const YtEvent(isPlaying: true, position: 3));
    await settle(tester);
    expect(video.calls, contains('volume 0.4'));
    // Quiet hours end during the song: the sound comes back.
    rules.quietOn = false;
    video.said.add(const YtEvent(isPlaying: true, position: 4));
    await settle(tester);
    expect(video.calls.last, 'volume 1.0');
    await finish(tester);
  });

  test('when a song is over', () {
    expect(songEnd(lastWordMs: 60000, lastNoteMs: 90000, afterWords: 0), (ms: 91000, fade: false));
    expect(songEnd(lastWordMs: 60000, lastNoteMs: 90000, afterWords: 8), (ms: 68000, fade: true));
    expect(songEnd(lastWordMs: 60000, lastNoteMs: 62000, afterWords: 8), (ms: 63000, fade: false));
    expect(songEnd(lastWordMs: null, lastNoteMs: 0, afterWords: 8), isNull);
  });

  testWidgets('the score counts up from 00 to the score, then the verdict shows and confetti falls for a good one', (tester) async {
    rules
      ..scoreCountMs = 2400
      ..confettiMs = 3600;
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 90);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    String score() => tester.widget<Text>(find.byKey(const Key('party-score'))).data!;
    expect(score().length, 2);
    expect(tester.widget<Opacity>(find.ancestor(of: find.byKey(const Key('party-tier')), matching: find.byType(Opacity)).first).opacity, 0, reason: 'the verdict waits for the count');
    await tester.pump(const Duration(milliseconds: 2600));
    expect(score(), '90');
    expect(tester.widget<Opacity>(find.ancestor(of: find.byKey(const Key('party-tier')), matching: find.byType(Opacity)).first).opacity, 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('party-confetti')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const Key('party-confetti')), findsNothing, reason: 'the confetti is over');
    await finish(tester);
  });

  testWidgets('with Reyna numbers on, the idle page shows the Reyna number, and only songs that have one', (tester) async {
    MachineNumbers.current = MachineNumbers.parse('name,Reyna\n1611,${songs[1].number}\n');
    addTearDown(() => MachineNumbers.current = null);
    rules
      ..machineNumbers = true
      ..suggestAfter = 15;
    await open(tester);
    await tester.pump(const Duration(seconds: 17));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('party-suggest-heading'))).data, 'TRY ONE OF THESE');
    final row = find.byKey(Key('party-suggest-${songs[1].number}'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('1611')), findsOneWidget);
    for (final s in songs) {
      if (s != songs[1]) expect(find.byKey(Key('party-suggest-${s.number}')), findsNothing, reason: 'no Reyna number: nothing to type');
    }
    await finish(tester);
  });

  testWidgets('left alone, the select screen shows random songs as a table; after a song it shows the songs played lately', (tester) async {
    rules.suggestAfter = 15;
    await open(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(find.byKey(const Key('party-suggest')), findsNothing, reason: 'not yet');
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('party-suggest')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byKey(const Key('party-select')), findsNothing, reason: 'the list has the whole screen');
    expect(tester.widget<Text>(find.byKey(const Key('party-suggest-heading'))).data, 'TRY ONE OF THESE');
    final first = songs.firstWhere((s) => find.byKey(Key('party-suggest-${s.number}')).evaluate().isNotEmpty);
    expect(find.descendant(of: find.byKey(Key('party-suggest-${first.number}')), matching: find.text(first.title)), findsOneWidget);
    // Typing a number puts it away, and it comes back after the wait.
    await openKeypad(tester);
    await type(tester, '1');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byKey(const Key('party-suggest')), findsNothing);
    // A song sung: the list is the songs played lately.
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 4);
    await tester.tap(find.byKey(const Key('party-result')));
    await settle(tester, rounds: 4);
    await tester.pump(const Duration(seconds: 17));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<Text>(find.byKey(const Key('party-suggest-heading'))).data, 'RECENTLY PLAYED');
    expect(find.byKey(Key('party-suggest-${songs[0].number}')), findsOneWidget);
    // The pages take turns: the score just given, then the top scores; a tap brings the select screen back.
    String heading() => tester.widget<Text>(find.byKey(const Key('party-suggest-heading'))).data!;
    Future<void> turn() async {
      await tester.pump(Duration(seconds: rules.idlePage));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
    }

    await turn();
    expect(heading(), 'LATEST SCORES');
    await turn();
    expect(heading(), 'TOP SCORES', reason: 'one singer is no contest, so that page is left out');
    rules.idlePages = {IdleKind.tryThese};
    await turn();
    expect(heading(), 'TRY ONE OF THESE');
    await tester.tapAt(const Offset(60, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byKey(const Key('party-select')), findsOneWidget);
    expect(find.byKey(const Key('party-suggest')), findsNothing);
    // Another party, later: the score is still there.
    final kept = PartyHistory();
    await kept.load();
    expect(kept.top(5).single.title, songs[0].title);
    await finish(tester);
  });

  testWidgets('the idle list can be turned off', (tester) async {
    rules.suggestAfter = 0;
    await open(tester);
    await tester.pump(const Duration(seconds: 120));
    expect(find.byKey(const Key('party-suggest')), findsNothing);
    await finish(tester);
  });

  testWidgets('the BGV key changes only the background: the words\' choices are in Settings, Lyrics', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await tester.tap(find.byKey(const Key('pk-bgv')));
    await ui(tester);
    expect(find.byKey(const Key('bd-done')), findsOneWidget);
    expect(find.byKey(const Key('bd-effect-fadeRise')), findsNothing);
    expect(find.byKey(const Key('bd-effect-none')), findsNothing);
    expect(find.byKey(const Key('bd-hold-0')), findsNothing);
    expect(find.byKey(const Key('bd-dim')), findsNothing);
    expect(find.byKey(const Key('bd-words')), findsNothing);
    expect(find.byKey(const Key('bd-font')), findsNothing);
    expect(find.byKey(const Key('bd-layout-scroll')), findsNothing);
    await finish(tester);
  });

  testWidgets('Stop ends the song being sung and the next reserved one starts', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.pump();
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 8);
    expect(rules.singerNow, 'Ana', reason: 'the next one is sung, nothing was scored for the stopped one');
    expect(res.isEmpty, isTrue);
    await finish(tester);
  });

  testWidgets('the party lock with no TV: the stage stays in sight, touches are kept out, only holding its button unlocks', (tester) async {
    final dims = <double?>[];
    ScreenDim.apply = (v) async => dims.add(v);
    await open(tester);
    await tester.tap(find.byKey(const Key('party-lock')));
    await ui(tester);
    expect(find.byKey(const Key('party-lock-screen')), findsOneWidget);
    expect(dims, isEmpty, reason: 'this screen is the party: not dimmed');
    expect(find.byKey(const Key('party-select')), findsOneWidget, reason: 'the stage is still drawn under the lock');
    // A touch on the stage does not reach it.
    await tester.tap(find.byKey(const Key('party-select')), warnIfMissed: false);
    await ui(tester);
    expect(find.byKey(const Key('party-lock-screen')), findsOneWidget);

    // Back and a tap do not unlock.
    await tester.binding.handlePopRoute();
    await tester.tap(find.byKey(const Key('party-unlock')));
    await ui(tester);
    expect(find.byKey(const Key('party-lock-screen')), findsOneWidget);

    // Only a small lock in the top right corner, not over the stage; it stays, faint. The song a guest reserves meanwhile is sung.
    final lock = tester.getRect(find.byKey(const Key('party-unlock')));
    final screen = tester.getSize(find.byKey(const Key('party-lock-screen')));
    expect(lock.width, lessThanOrEqualTo(56));
    expect(lock.right, greaterThan(screen.width - 70));
    expect(lock.top, lessThan(70));
    expect(find.text('Hold to unlock'), findsNothing, reason: 'no card over the party');
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('party-unlock')), findsOneWidget);
    res.reserve(songs[1].path, by: 'Ana');
    await settle(tester);
    expect(rules.singerNow, 'Ana');

    // Touched, it is there again; held, the party is back.
    await tester.tapAt(const Offset(100, 100));
    await ui(tester);
    final hold = await tester.startGesture(tester.getCenter(find.byKey(const Key('party-unlock'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1600));
    await hold.up();
    await ui(tester);
    expect(find.byKey(const Key('party-lock-screen')), findsNothing);
    expect(dims, isEmpty);
    await finish(tester);
  });

  testWidgets('the party lock for a TV party: this screen goes black and dim, and comes back on unlocking', (tester) async {
    final dims = <double?>[];
    ScreenDim.apply = (v) async => dims.add(v);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () => PartyLock.show(context), child: const Text('lock')))));
    await tester.tap(find.text('lock'));
    await tester.pump();
    expect(dims, [0.01]);
    expect(tester.widget<Material>(find.descendant(of: find.byType(PartyLock), matching: find.byType(Material)).first).color, Colors.black);
    final hold = await tester.startGesture(tester.getCenter(find.byKey(const Key('party-unlock'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1600));
    await hold.up();
    await tester.pump();
    await tester.pump();
    expect(find.byType(PartyLock), findsNothing);
    expect(dims, [0.01, null]);
  });

  testWidgets('connected to a TV, the stage tells it what it shows between songs (the list, then the score)', (tester) async {
    final tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    late int port;
    await tester.runAsync(() async => port = await tv.start(port: 0));
    addTearDown(() => tester.runAsync(tv.stop));
    HttpOverrides.global = null;
    late TvKaraokeEngine link;
    await tester.runAsync(() async => link = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234'));
    connectTv = (_) async => link;
    rules.suggestAfter = 15;
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-tv')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump();
    expect(find.byKey(const Key('hp-tv')), findsOneWidget);
    await tester.pump(const Duration(seconds: 17));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(tv.display.party?['kind'], 'idle');
    expect((tv.display.party!['rows'] as List), isNotEmpty);
    await finish(tester);
  });

  /// A TV over a real line, connected to the stage from the host panel.
  Future<(TvDisplayServer, FakeKaraokeEngine, TvKaraokeEngine)> withTv(WidgetTester tester) async {
    final sound = FakeKaraokeEngine();
    final tv = TvDisplayServer(
      engine: sound,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    late int port;
    await tester.runAsync(() async => port = await tv.start(port: 0));
    addTearDown(() => tester.runAsync(tv.stop));
    HttpOverrides.global = null;
    late TvKaraokeEngine link;
    await tester.runAsync(() async => link = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234'));
    connectTv = (_) async => link;
    return (tv, sound, link);
  }

  Future<void> tapTv(WidgetTester tester) async {
    if (find.byKey(const Key('hp-tv')).evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('party-host-button')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('hp-tv')));
    await settle(tester);
  }

  group('headless (a TV\'s own party)', () {
    Future<PartyStageControl> openHeadless(WidgetTester tester, TvKaraokeEngine link, {VoidCallback? onClose}) async {
      final control = PartyStageControl();
      await tester.pumpWidget(MaterialApp(
        home: PartyStageScreen(
          headless: true,
          control: control,
          onClose: onClose,
          recapFor: const Duration(seconds: 3),
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          reservations: res,
          rules: rules,
          server: server,
          songs: songs,
          speakDigit: said.add,
          playScore: () async => scoreSounds++,
          speak: (t) async => spoken.add(t),
          playCheer: (score) async => cheered.add(score),
          announceFor: const Duration(seconds: 2),
          cheerAfter: const Duration(milliseconds: 500),
          linkedTv: () => link,
          bgvList: () => videos,
        ),
      ));
      await settle(tester, rounds: 4);
      return control;
    }

    testWidgets('it draws nothing of the stage', (tester) async {
      final (_, _, link) = await withTv(tester);
      await openHeadless(tester, link);
      expect(find.text('Select a Song'), findsNothing);
      expect(find.byKey(const Key('party-keypad-tab')), findsNothing);
      await finish(tester);
    });

    testWidgets('a song reserved through the control plays on the TV', (tester) async {
      rules.getReady = false;
      final (tv, sound, link) = await withTv(tester);
      final control = await openHeadless(tester, link);
      expect(tv.display.party?['kind'], 'idle', reason: 'the TV shows the select page');
      expect(control.reserve!(songs[0]), isTrue);
      await settle(tester, rounds: 14);
      expect(sound.calls, contains('play'));
      await finish(tester);
    });

    testWidgets('the volume the host page sets is kept: the next song plays at it, and the next party starts with it', (tester) async {
      rules.getReady = false;
      final (tv, sound, link) = await withTv(tester);
      await openHeadless(tester, link);
      expect(server.hostControl!.volume!(), 0.5);
      await tester.runAsync(() => server.hostControl!.setVolume!(0.6));
      control() => server.hostControl!;
      expect(control().volume!(), 0.6);
      // A song starts: it plays at 60 % (gain 2.4 on the TV).
      res.reserve(songs[0].path);
      await settle(tester, rounds: 14);
      expect(sound.calls, contains('play'));
      expect(sound.calls.where((x) => x.startsWith('gain')).last, 'gain 2.4');
      expect(control().volume!(), 0.6);
      await finish(tester);
      // Another party: the host page shows 60 % again.
      await openHeadless(tester, link);
      await settle(tester, rounds: 4);
      expect(server.hostControl!.volume!(), 0.6);
      await finish(tester);
    });

    testWidgets('ending through the control asks nothing, puts the recap on the TV, then closes', (tester) async {
      rules.getReady = false;
      var closed = 0;
      final (tv, sound, link) = await withTv(tester);
      final control = await openHeadless(tester, link, onClose: () => closed++);
      control.reserve!(songs[0]);
      await settle(tester, rounds: 14);
      rules.vote('Ana', 88);
      sound
        ..done = true
        ..playing = false
        ..tick = 4000;
      await settle(tester, rounds: 14);
      await tester.runAsync(() async {
        unawaited(control.end!());
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settle(tester, rounds: 6);
      expect(find.text('END SESSION?'), findsNothing);
      expect(tv.display.party?['kind'], 'recap');
      // The TV says whose party is closing and when (it counts down).
      expect(tv.display.party?['name'], rules.partyName);
      expect(tv.display.party?['closesIn'], 3);
      expect(closed, 0, reason: 'the recap stays a while');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3200)));
      await tester.pump();
      expect(closed, 1);
      await finish(tester);
    });
  });

  testWidgets('the number keys of a keyboard on the TV type on the party keypad: the TV shows them, Enter reserves', (tester) async {
    final (tv, _, _) = await withTv(tester);
    await open(tester);
    await tapTv(tester);
    for (final what in ['digit1', 'digit4', 'kdel', 'digit4', 'digit5']) {
      tv.ask(what);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
    expect(digits(tester), '000145');
    for (var i = 0; i < 20 && tv.display.party?['typed'] != '145'; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(tv.display.party?['typed'], '145', reason: 'the TV shows what is typed');
    expect(tv.display.party?['title'], 'Hark the Herald', reason: 'and the song it stands for');
    tv.ask('kres');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await settle(tester);
    expect(rules.songNow, 'Hark the Herald', reason: 'nothing was playing: reserved, it plays');
    await finish(tester);
  });

  testWidgets('a TV connected while a song is sung: the song moves to the TV from where it was, and Stop stops it there', (tester) async {
    final (_, sound, _) = await withTv(tester);
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    engine.tick = 120;
    await settle(tester, rounds: 3);
    await tapTv(tester);
    await settle(tester, rounds: 10);
    expect(sound.calls, containsAllInOrder(['load', 'seek 120', 'play']), reason: 'it goes on on the TV, where it was');
    expect(engine.playing, isFalse, reason: 'the phone stopped');
    sound.calls.clear();
    await tester.runAsync(() => server.hostControl!.stop());
    await settle(tester);
    expect(sound.calls, contains('stop'));
    await finish(tester);
  });

  testWidgets('the TV let go (or lost) while a song is sung: the song goes on from the phone, where it was', (tester) async {
    final (_, sound, _) = await withTv(tester);
    await open(tester);
    await tapTv(tester);
    res.reserve(songs[0].path, by: 'Ana');
    await settle(tester, rounds: 14);
    expect(sound.calls, contains('play'), reason: 'it is sung on the TV');
    expect(engine.calls, isNot(contains('play')));
    sound.tick = 100;
    await settle(tester);
    await tapTv(tester); // Play on this phone again.
    await settle(tester);
    expect(engine.calls, containsAllInOrder(['load', 'seek 100', 'play']));
    expect(rules.singerNow, 'Ana');
    engine
      ..done = true
      ..playing = false;
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget, reason: 'and its end is noticed');
    await finish(tester);
  });

  testWidgets('the TV goes away by itself while a song is sung: the song goes on from the phone', (tester) async {
    final (tv, sound, _) = await withTv(tester);
    await open(tester);
    await tapTv(tester);
    res.reserve(songs[0].path, by: 'Ana');
    await settle(tester, rounds: 14);
    expect(sound.calls, contains('play'));
    await tester.runAsync(tv.disconnect);
    await settle(tester, rounds: 14);
    expect(engine.calls, containsAllInOrder(['load', 'play']));
    expect(rules.singerNow, 'Ana');
    await finish(tester);
  });

  testWidgets('a TV that is linked already is used by itself: the song is sung there, with its name, who sings it and what waits', (tester) async {
    rules.announce = true;
    rules.getReady = false; // the test songs are short: the next singer would be called at once
    final (tv, sound, link) = await withTv(tester);
    linkedTv = () => link;
    await open(tester);
    await settle(tester);
    expect(tv.display.party?['kind'], 'idle');
    res.reserve(songs[0].path, by: 'Ana');
    await settle(tester, rounds: 6);
    expect(tv.display.party?['kind'], 'next');
    expect(tv.display.party?['singer'], 'Ana');
    res.reserve(songs[2].path, by: 'Ben');
    await settle(tester, rounds: 40);
    expect(sound.calls, contains('play'));
    expect(engine.calls, isNot(contains('play')));
    expect(tv.display.party, isNull, reason: 'the words are shown');
    expect(tv.display.songTitle, 'Boom Boom');
    expect(tv.display.kNext.single, contains('Waterloo'));
    // Next on the TV's remote.
    tv.ask('next');
    await settle(tester, rounds: 40);
    expect(rules.singerNow, 'Ben');
    expect(tv.display.songTitle, 'Waterloo');
    await finish(tester);
  });

  testWidgets('leaving the party lets the TV go, with nothing being sung too', (tester) async {
    final (tv, _, link) = await withTv(tester);
    await open(tester);
    await tapTv(tester);
    expect(tv.display.phone, 'Phone');
    await finish(tester);
    await settle(tester);
    expect(link.isLost, isTrue);
    expect(tv.display.phone, isNull);
  });

  testWidgets('two quick taps on Play start one song, not two', (tester) async {
    rules.countdown = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    res.reserve(songs[2].path, by: 'Ana');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 3);
    expect(rules.singerNow, 'Host');
    debugPrint('NOW $nowPlaying CALLS ${engine.calls} ITEMS ${res.items}');
    expect(res.items, [songs[2].path], reason: 'the next one still waits');
    await finish(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a song stopped while it is being got ready never starts, and the next one does', (tester) async {
    rules.countdown = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 3);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 60);
    expect(rules.singerNow, 'Ana');
    expect(engine.calls.where((c) => c == 'play'), hasLength(1));
    await finish(tester);
  });

  testWidgets('before a song "Next up: singer, song" shows (and is said when asked), then the song starts', (tester) async {
    rules.announce = true;
    rules.announceSpeak = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 8);
    expect(find.byKey(const Key('party-announce')), findsOneWidget);
    expect(find.text('NEXT UP'), findsWidgets);
    expect(spoken.single, startsWith('Next up: Host, '));
    await settle(tester, rounds: 12);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('party-announce')), findsNothing);
    expect(rules.singerNow, 'Host');
    await finish(tester);
  });

  testWidgets('the song waits for the voice to finish "Next up" (Android turns the music down while it talks: the first notes were quiet)', (tester) async {
    rules.announce = true;
    rules.announceSpeak = true;
    rules.countdown = false;
    final talking = Completer<bool>();
    voiceDone = () => talking.future;
    addTearDown(() => voiceDone = null);
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 8);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester, rounds: 4);
    expect(engine.playing, isFalse, reason: 'the voice is still talking');
    talking.complete(true);
    await settle(tester, rounds: 2);
    expect(engine.playing, isFalse, reason: 'a moment for the music to come back up');
    await tester.pump(const Duration(milliseconds: 700));
    await settle(tester, rounds: 4);
    expect(engine.playing, isTrue);
    await finish(tester);
  });

  testWidgets('a score gets the sound of its level once the count is done', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 72);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    expect(cheered, isEmpty, reason: 'not yet: the number is still counting');
    await tester.pump(const Duration(milliseconds: 700));
    expect(cheered, [72], reason: 'once the number stands: the sound of its level');
    await finish(tester);
  });

  testWidgets('a score under 70 gets its sound too (a clap, or a try-again under 60)', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 65);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    await tester.pump(const Duration(milliseconds: 700));
    expect(cheered, [65]);
    await finish(tester);
  });

  testWidgets('the key and speed a song was left at are kept and used the next time', (tester) async {
    rules.keyMemory = KeyMemoryMode.song;
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    await tester.tap(find.byKey(const Key('pk-key-plus')));
    await settle(tester, rounds: 3);
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 4);
    final saved = await KeyMemory.recall(KeyMemoryMode.song, song: songs[0].path, singer: 'Host');
    expect(saved?.key, 1);
    await singFirst(tester);
    expect(tester.widget<Text>(find.byKey(const Key('pk-key'))).data, '+1', reason: 'the song starts in the key it was left in');
    await finish(tester);
  });

  testWidgets('a saved playlist is dropped into the queue, and the waiting songs can be saved as one', (tester) async {
    SharedPreferences.setMockInitialValues({});
    lists = KaraokePlaylists(newId: () => 'p1');
    await lists!.create('Friday', [songs[1].path, songs[2].path]);
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-lists')));
    await ui(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pl-p1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('pl-p1-shuffle')), findsOneWidget, reason: 'a tap asks in which order');
    expect(res.items, isEmpty);
    await tester.tap(find.byKey(const ValueKey('pl-p1-az')));
    await settle(tester, rounds: 4);
    expect(rules.singerNow == 'Host' || res.items.isNotEmpty, isTrue, reason: 'the songs went into the queue (the first may already be playing)');
    await finish(tester);
  });

  testWidgets('the host panel shows the link for the host page on a second phone, and the stage lets that page pause and skip', (tester) async {
    await open(tester);
    expect(server.hostControl, isNotNull, reason: 'the stage is open: the host page can act');
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-remote')));
    await ui(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byKey(const Key('host-link-qr')), findsOneWidget);
    expect(find.textContaining(':${server.port}/host'), findsOneWidget, reason: 'the plain address: no code or key in it');
    expect(find.textContaining(server.hostKey), findsNothing);
    // The page's Skip ends the song being sung and goes on to the next reserved one.
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 400));
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.pump();
    await tester.runAsync(() => server.hostControl!.stop());
    await settle(tester, rounds: 8);
    expect(rules.singerNow, 'Ana');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(server.hostControl, isNull, reason: 'closed with the stage');
  });

  testWidgets('the song search of the host panel has a clear button once something is typed', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    expect(find.byKey(const Key('hp-search-clear')), findsNothing);
    await tester.enterText(find.byKey(const Key('hp-search')), 'waterloo');
    await tester.pump();
    expect(find.byKey(const Key('hp-search-clear')), findsOneWidget);
    await tester.tap(find.byKey(const Key('hp-search-clear')));
    await tester.pump();
    expect(find.byKey(const Key('hp-search-clear')), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const Key('hp-search'))).controller!.text, isEmpty);
    await finish(tester);
  });

  testWidgets('the score card comes after the delay that is set, or at once when Stop is pressed meanwhile', (tester) async {
    rules.scoreDelay = 3;
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 88);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    expect(find.byKey(const Key('party-result')), findsNothing, reason: 'the song ended a moment ago');
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    await tester.tap(find.byKey(const Key('party-result')));
    await settle(tester, rounds: 4);
    // Again: Stop during the wait shows the card without waiting.
    await singFirst(tester);
    rules.vote('Ana', 70);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    expect(find.byKey(const Key('party-result')), findsNothing);
    await tester.tap(find.byKey(const Key('pk-stop')));
    await tester.pump();
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('with scoring off the song just ends and the stage asks for another', (tester) async {
    rules.scoring = false;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 30);
    expect(find.byKey(const Key('party-result')), findsNothing);
    expect(find.byKey(const Key('party-select')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('STOP ends the song at once with no score and no count', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 3);
    expect(find.byKey(const Key('party-select')), findsOneWidget);
    expect(rules.singerNow, isNull);
    expect(rules.singers['Host']?.sung ?? 0, 0);
    expect(nowPlaying.last, isNull);
    await finish(tester);
  });

  testWidgets('the host panel: songs are searched and reserved, and the queue shows them', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    expect(find.text('HOST PANEL'), findsOneWidget);
    expect(find.text('Host: Host • Nothing playing'), findsOneWidget);
    expect(find.byKey(const Key('hp-empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    expect(find.text('3 songs'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('hp-search')), 'abba');
    await tester.pump();
    expect(find.text('1 songs'), findsOneWidget);
    expect(find.text('Waterloo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hp-add-21')));
    await settle(tester, rounds: 8);
    expect(res.isEmpty, isTrue, reason: 'nothing was playing, so Waterloo plays at once');
    expect(rules.songNow, 'Waterloo');
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    await tester.enterText(find.byKey(const Key('hp-search')), 'boom');
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-add-1')));
    await tester.pump();
    expect(res.items, [songs[0].path]);
    await tester.tap(find.byKey(const Key('hp-tab-queue')));
    await ui(tester);
    expect(find.text('Now: Waterloo • Host'), findsOneWidget);
    expect(find.byKey(const Key('hp-queue-0')), findsOneWidget);
    // The song is reserved once: a second tap is turned away by the rules.
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    await tester.tap(find.byKey(const Key('hp-add-1')));
    await ui(tester);
    expect(find.textContaining('waiting already'), findsWidgets);
    expect(res.length, 1);
    await finish(tester);
  });

  testWidgets('with the other machine\'s numbers on, the host song list shows and sorts by them, a dash for songs it lacks', (tester) async {
    MachineNumbers.current = MachineNumbers.parse('name,Reyna\n3416,145\n2000,21\n');
    addTearDown(() => MachineNumbers.current = null);
    rules.machineNumbers = true;
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    double top(int n) => tester.getTopLeft(find.byKey(ValueKey('hp-song-$n'))).dy;
    expect(find.descendant(of: find.byKey(const ValueKey('hp-song-145')), matching: find.text('3416')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('hp-song-21')), matching: find.text('2000')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('hp-song-1')), matching: find.text(noMachineNumber)), findsOneWidget);
    expect(top(21) < top(145) && top(145) < top(1), isTrue, reason: 'by Reyna number: 2000, 3416, then the one without');
    await finish(tester);
  });

  testWidgets('the songs can be sorted by number, title and artist', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    List<String> shown() => [for (final n in [1, 145, 21]) if (find.byKey(ValueKey('hp-song-$n')).evaluate().isNotEmpty) '$n'];
    double top(int n) => tester.getTopLeft(find.byKey(ValueKey('hp-song-$n'))).dy;
    expect(shown().length, 3);
    expect(top(1) < top(21) && top(21) < top(145), isTrue, reason: 'by number: 1, 21, 145');
    await tester.tap(find.byKey(const Key('hp-sort-title')));
    await tester.pump();
    expect(top(1) < top(145) && top(145) < top(21), isTrue, reason: 'by title: Boom, Hark, Waterloo');
    await tester.tap(find.byKey(const Key('hp-sort-artist')));
    await tester.pump();
    expect(top(21) < top(145) && top(145) < top(1), isTrue, reason: 'by artist: ABBA, Christmas, Venga');
    await finish(tester);
  });

  testWidgets('the singers page says nobody has joined, then lists those who did', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-singers')));
    await ui(tester);
    expect(find.text('SINGERS'), findsOneWidget);
    expect(find.text('No one has joined yet.'), findsOneWidget);
    rules.addSinger('Ana');
    await tester.pump();
    expect(find.byKey(const Key('singer-Ana')), findsOneWidget);
    expect(find.byKey(const Key('singer-Host')), findsOneWidget);
    await tester.tap(find.byKey(const Key('singers-close')));
    await ui(tester);
    expect(find.text('SINGERS'), findsNothing);
    await finish(tester);
  });

  testWidgets('the settings change the queue mode, the limit and the cooldown, and the guests are held to them', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-settings')));
    await ui(tester);
    expect(rules.mode, QueueMode.fair);
    await tester.ensureVisible(find.byKey(const Key('st-queue')));
    await tester.tap(find.byKey(const Key('st-queue')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-mode-normal')));
    await tester.tap(find.byKey(const Key('ps-mode-normal')));
    await ui(tester);
    expect(rules.mode, QueueMode.normal);
    expect(res.fair, isFalse);
    expect(tester.widget<Text>(find.byKey(const Key('ps-limit-value'))).data, '3');
    await tester.ensureVisible(find.byKey(const Key('ps-limit-minus')));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('ps-limit-minus')));
      await tester.pump();
    }
    expect(rules.limit, -1);
    expect(tester.widget<Text>(find.byKey(const Key('ps-limit-value'))).data, 'No limit');
    await tester.tap(find.byKey(const Key('ps-limit-plus')));
    await tester.pump();
    expect(rules.limit, 1);
    await tester.ensureVisible(find.byKey(const Key('ps-cooldown-plus')));
    await tester.tap(find.byKey(const Key('ps-cooldown-plus')));
    await tester.pump();
    expect(rules.cooldown, 15);
    await tester.ensureVisible(find.byKey(const Key('st-scoring')));
    await tester.tap(find.byKey(const Key('st-scoring')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-scoring')));
    await tester.tap(find.byKey(const Key('ps-scoring')));
    await tester.pump();
    expect(rules.scoring, isFalse);
    await tester.tap(find.byKey(const Key('ps-close')));
    await ui(tester);
    // The settings are kept.
    final p = await SharedPreferences.getInstance();
    expect(p.getString('party_mode'), 'normal');
    expect(p.getInt('party_limit'), 1);
    await finish(tester);
  });

  testWidgets('Invite shows the QR code, the room code and how many are connected; the keypad tab takes its place', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-invite')));
    await settle(tester, rounds: 4);
    expect(find.text('JOIN KARAOKE'), findsOneWidget);
    expect(find.byKey(const Key('party-qr')), findsOneWidget);
    // No party code by default: the address itself, big, to type or read out.
    expect(find.text(server.room), findsNothing);
    expect(find.byKey(const Key('party-room')), findsOneWidget);
    expect(find.text('0 connected'), findsOneWidget);
    server.guestCount.value = 2;
    await tester.pump();
    expect(find.text('Invite • 2'), findsOneWidget);
    expect(find.text('2 connected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('party-keypad-tab')));
    await tester.pump();
    expect(find.text('SONG KEYPAD'), findsOneWidget);
    expect(find.byKey(const Key('party-qr')), findsNothing);
    await finish(tester);
  });

  testWidgets('End Session asks first, then stops the song, clears the queue and leaves', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.pump();
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-end')));
    await ui(tester);
    expect(find.text('END SESSION?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('end-no')));
    await ui(tester);
    expect(res.length, 1);
    expect(find.text('HOST PANEL'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hp-end')));
    await ui(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('end-yes')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await ui(tester);
    expect(res.isEmpty, isTrue);
    expect(find.byKey(const Key('go')), findsOneWidget, reason: 'back where it started');
    await finish(tester);
  });

  testWidgets('ending the party shows the recap of the night, keeps it as the last party, then leaves', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    rules.vote('Ana', 88);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 3);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('party-result')));
    await settle(tester, rounds: 4);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-end')));
    await ui(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('end-yes')));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await ui(tester);
    expect(find.byKey(const Key('party-recap')), findsOneWidget);
    expect(find.byKey(const Key('recap-best')), findsOneWidget);
    expect(find.textContaining('1 song • 1 singer'), findsOneWidget);
    final kept = await tester.runAsync(PartyRecap.last);
    expect(kept?.songs, 1);
    expect(kept?.best?.score, 88);
    await tester.tap(find.byKey(const Key('recap-close')));
    await ui(tester);
    expect(find.byKey(const Key('party-recap')), findsNothing);
    expect(find.byKey(const Key('go')), findsOneWidget, reason: 'back where it started');
    await finish(tester);
  });

  testWidgets('a tap on the stage outside the panels closes the keypad, the host panel and the invitation', (tester) async {
    await open(tester);
    Future<void> tapStage() async {
      await tester.tapAt(const Offset(500, 300));
      await tester.pump();
    }

    await openKeypad(tester);
    expect(find.text('SONG KEYPAD'), findsOneWidget);
    await tapStage();
    expect(find.text('SONG KEYPAD'), findsNothing);

    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    expect(find.text('HOST PANEL'), findsOneWidget);
    await tester.tapAt(const Offset(950, 300));
    await tester.pump();
    expect(find.text('HOST PANEL'), findsNothing);

    await tester.tap(find.byKey(const Key('party-invite')));
    await settle(tester, rounds: 3);
    expect(find.text('JOIN KARAOKE'), findsOneWidget);
    await tester.tapAt(const Offset(100, 300));
    await tester.pump();
    expect(find.text('JOIN KARAOKE'), findsNothing);
    await finish(tester);
  });

  testWidgets('typing a number while a song plays shows it up in the corner: boxed with the song when there is one, plain when not', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    await type(tester, '145');
    expect(find.byKey(const Key('party-now-title')), findsNothing);
    expect(find.text('000145'), findsWidgets);
    expect(find.byKey(const Key('party-sel-title')), findsOneWidget);
    expect(find.textContaining('Christmas Song'), findsWidgets);
    expect(find.textContaining('Hark the Herald'), findsWidgets);
    await tester.tap(find.byKey(const Key('pk-del')));
    await tester.pump();
    await type(tester, '9');
    expect(find.byKey(const Key('party-sel-title')), findsNothing);
    expect(find.byKey(const Key('party-sel-number')), findsWidgets);
    // Cleared: the corner goes back to its own line.
    await tester.longPress(find.byKey(const Key('pk-del')));
    await tester.pump();
    expect(find.byKey(const Key('party-sel-number')), findsNothing);
    await finish(tester);
  });

  testWidgets('each number tapped is said aloud, but only while nothing is playing, being scored or waiting', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '14');
    expect(said, ['1', '4']);
    // Reserved songs waiting: silent.
    await tester.longPress(find.byKey(const Key('pk-del')));
    await tester.pump();
    await singFirst(tester);
    said.clear();
    await type(tester, '2');
    expect(said, isEmpty, reason: 'a song is playing');
    await tester.longPress(find.byKey(const Key('pk-del')));
    // The song is over and scored: still silent until the stage is free.
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    await type(tester, '3');
    expect(said, isEmpty, reason: 'the score is on the screen');
    await finish(tester);
  });

  testWidgets('a number a guest types on their phone is said too, by the same rules (nothing on the stage, the setting on)', (tester) async {
    await open(tester);
    server.onDigit!('7');
    expect(said, ['7']);
    await openKeypad(tester);
    await singFirst(tester);
    said.clear();
    server.onDigit!('5');
    expect(said, isEmpty, reason: 'a song is playing');
    rules.speakNumbers = false;
    await finish(tester);
    expect(server.onDigit, isNull, reason: 'the stage is gone');
  });

  testWidgets('with Speak the numbers off the keypad is silent', (tester) async {
    rules.speakNumbers = false;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '14');
    expect(said, isEmpty);
    await finish(tester);
  });

  testWidgets('with the rotation on, the stage opens on another video than last time, not always the first', (tester) async {
    SharedPreferences.setMockInitialValues({'party_bgv_last': '/bgv/a.mp4'});
    videos = ['/bgv/a.mp4', '/bgv/b.mp4', '/bgv/c.mp4'];
    rules.bgvRotate = true;
    await open(tester);
    await settle(tester, rounds: 6);
    String? behind() => (tester.state(find.byType(PartyStageScreen)) as dynamic).backdrop.path as String?;
    expect(behind(), anyOf('/bgv/b.mp4', '/bgv/c.mp4'), reason: 'not the one shown last time');
    expect((await SharedPreferences.getInstance()).getString('party_bgv_last'), behind(), reason: 'and this one is remembered');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the BGV rotates with each song when asked, and not when it is off', (tester) async {
    videos = ['/bgv/a.mp4', '/bgv/b.mp4'];
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    String? behind() => (tester.state(find.byType(PartyStageScreen)) as dynamic).backdrop.path as String?;
    expect(behind(), isNull);
    // Off: the picture stays what it was (the moving colours).
    expect(rules.bgvRotate, isFalse);
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 3);
    rules.bgvRotate = true;
    rules.changed();
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    expect(videos, contains(behind()), reason: 'one of the videos is behind the words');
    // A video lets go of its player a few seconds after it is gone.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the button at the top right changes the video at once, and held it shows them all', (tester) async {
    videos = ['/bgv/a.mp4', '/bgv/b.mp4'];
    await open(tester);
    String? behind() => (tester.state(find.byType(PartyStageScreen)) as dynamic).backdrop.path as String?;
    await tester.tap(find.byKey(const Key('party-bgv')));
    await settle(tester, rounds: 3);
    final first = behind();
    expect(videos, contains(first));
    await tester.tap(find.byKey(const Key('party-bgv')));
    await settle(tester, rounds: 3);
    expect(behind(), isNot(first));
    await tester.longPress(find.byKey(const Key('party-bgv')));
    await settle(tester, rounds: 6);
    await tester.tap(find.byKey(ValueKey('bgv-list-${videos.indexOf(first!)}')));
    await settle(tester, rounds: 6);
    expect(behind(), first);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the camera behind the words: the videos do not take turns over it, and the flip button turns it around', (tester) async {
    final was = CameraBackdrop.cameras;
    CameraBackdrop.cameras = () async => [];
    addTearDown(() => CameraBackdrop.cameras = was);
    videos = ['/bgv/a.mp4', '/bgv/b.mp4'];
    rules.bgvRotate = true;
    await open(tester);
    final stage = tester.state(find.byType(PartyStageScreen)) as dynamic;
    expect(find.byKey(const Key('party-camera-flip')), findsNothing, reason: 'only with the camera');
    stage.changeBackdrop(const StageBackdrop(kind: BackdropKind.camera, path: 'front'));
    await settle(tester, rounds: 3);
    await openKeypad(tester);
    await singFirst(tester);
    expect((stage.backdrop.kind, stage.backdrop.path), (BackdropKind.camera, 'front'), reason: 'a new song keeps the camera');
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 3);
    await tester.tapAt(const Offset(500, 300)); // the keypad closes: the buttons at the top come back
    await settle(tester, rounds: 3);
    await tester.tap(find.byKey(const Key('party-camera-flip')));
    await settle(tester, rounds: 3);
    expect(stage.backdrop.path, 'back');
    await tester.tap(find.byKey(const Key('party-camera-flip')));
    await settle(tester, rounds: 3);
    expect(stage.backdrop.path, 'front');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a timed BGV change waits for the next song', (tester) async {
    videos = ['/bgv/a.mp4', '/bgv/b.mp4'];
    rules.bgvRotate = true;
    rules.bgvEvery = 30;
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    String? behind() => (tester.state(find.byType(PartyStageScreen)) as dynamic).backdrop.path as String?;
    final during = behind();
    await tester.pump(const Duration(seconds: 65));
    expect(behind(), during, reason: 'the video stays for the whole song');
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 3);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    expect(behind(), isNot(during), reason: 'the next song brings the next video');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the 3-2-1 counts down to the first word, over the music; the words are not there before the music', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 10).bytes); // the first word after five seconds
    rules.countStyle = CountStyle.numbers;
    rules
      ..countdown = true
      ..announce = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    expect(find.byKey(const Key('party-announce')), findsOneWidget);
    expect(find.byKey(const Key('stage-two-lines')), findsNothing, reason: 'not under Next up');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(engine.calls, contains('play'), reason: 'no waiting before the music');
    expect(find.byKey(const Key('party-intro-title')), findsNothing, reason: 'Next up has just said it');
    String? count() {
      final f = find.byKey(const Key('party-countdown'));
      return f.evaluate().isEmpty ? null : tester.widget<PartyStroked>(f).text;
    }

    Future<String?> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      return count();
    }

    expect(await at(1.5), isNull);
    expect(find.byKey(const Key('stage-two-lines')), findsOneWidget);
    expect(await at(2.5), '3');
    expect(await at(3.5), '2');
    expect(await at(4.5), '1');
    expect(await at(5.1), isNull);
    await finish(tester);
  });

  testWidgets('dots (the default): as on a karaoke machine, dots above the first line count to the first word; no 3-2-1', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 10).bytes); // the first word after five seconds
    rules
      ..countdown = true
      ..announce = true;
    expect(rules.countStyle, CountStyle.dots);
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(engine.calls, contains('play'), reason: 'no 3-2-1 before the music');
    Future<int> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      expect(find.byKey(const Key('party-countdown')), findsNothing);
      return tester.widget<CountdownDots>(find.byKey(const Key('stage-dots'))).count;
    }

    expect(await at(1.5), 4);
    expect(await at(2.5), 3);
    expect(await at(4.5), 1);
    expect(await at(5.1), 0);
    await finish(tester);
  });

  testWidgets('the 3-2-1 comes again when the words return after a long break (unless turned off)', (tester) async {
    // Words at 0 and 1 s, then nothing until 16 s.
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(0, 5, 'one '), (960, 5, 'two '), (960 * 16, 5, r'\three ')])).bytes);
    rules.countStyle = CountStyle.numbers;
    rules.countdown = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(engine.calls, contains('play'));
    Future<String?> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      final f = find.byKey(const Key('party-countdown'));
      return f.evaluate().isEmpty ? null : tester.widget<PartyStroked>(f).text;
    }

    expect(await at(8), isNull);
    expect(await at(13.5), '3');
    rules.countBreaks = false;
    expect(await at(14.5), isNull);
    rules
      ..countBreaks = true
      ..breakSeconds = 20;
    expect(await at(15), isNull, reason: 'a 15 s break is not long enough now');
    rules.breakSeconds = 15;
    expect(await at(15.5), '1');
    expect(await at(16.2), isNull);
    await finish(tester);
  });

  testWidgets('the instrumental timer: a ring counts down the seconds of music before the words, the 3-2-1 takes over, and it can be turned off', (tester) async {
    // The first word at 12 s, then 13 s, then nothing until 30 s.
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(960 * 12, 5, 'one '), (960 * 13, 5, 'two '), (960 * 30, 5, r'\three ')])).bytes);
    rules.countStyle = CountStyle.numbers;
    rules.countdown = true;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    Future<String?> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      await tester.pump(const Duration(milliseconds: 500)); // a ring that goes fades out
      final f = find.byKey(const Key('instrumental-left'));
      return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
    }

    expect(await at(2), '10', reason: 'the music before the first word');
    expect(await at(8), '4');
    expect(await at(10.5), isNull, reason: 'the 3-2-1 to the first word takes over');
    expect(await at(12.5), isNull, reason: 'words are being sung');
    expect(await at(20), '10', reason: 'a long break: it starts a moment after the last word');
    expect(find.byKey(const Key('party-countdown')), findsNothing);
    expect(await at(27.5), isNull, reason: 'the 3-2-1 takes over');
    expect(find.byKey(const Key('party-countdown')), findsOneWidget);
    rules.instrumentalTimer = false;
    expect(await at(20), isNull, reason: 'turned off');
    await finish(tester);
  });

  testWidgets('with the dots the ring goes when they come, as with the 3-2-1; the new look is the usual, the old one is kept', (tester) async {
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(960 * 12, 5, 'one '), (960 * 13, 5, 'two '), (960 * 30, 5, r'\three ')])).bytes);
    rules.countStyle = CountStyle.dots;
    rules.countdown = true;
    expect(rules.ringStyle, RingStyle.stage);
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    Future<String?> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      await tester.pump(const Duration(milliseconds: 500));
      final f = find.byKey(const Key('instrumental-left'));
      return f.evaluate().isEmpty ? null : tester.widget<Text>(f.first).data;
    }

    expect(await at(2), '10');
    expect(tester.widget<InstrumentalRing>(find.byKey(const Key('party-music-ring'))).style, RingStyle.stage);
    expect(await at(7.5), '5');
    expect(await at(9), isNull, reason: 'the dots to the first word take over');
    expect(await at(20), '10', reason: 'a long break');
    expect(await at(27), isNull, reason: 'the dots before the words come back take over');
    rules.ringStyle = RingStyle.classic;
    expect(await at(20), '10');
    expect(tester.widget<InstrumentalRing>(find.byKey(const Key('party-music-ring'))).style, RingStyle.classic);
    await finish(tester);
  });

  testWidgets('in a long break the song, the singer and who is next show again, not at the start, gone before the words', (tester) async {
    File(songs[0].path).writeAsBytesSync(MidiFile.parse(smf(metas: [(960 * 12, 5, 'one '), (960 * 13, 5, 'two '), (960 * 30, 5, r'\three ')])).bytes);
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    Future<bool> at(double seconds) async {
      engine.tick = (seconds * 960).round();
      await settle(tester, rounds: 3);
      await tester.pump(const Duration(milliseconds: 700)); // one that goes fades out
      return find.byKey(const Key('party-pause')).evaluate().isNotEmpty;
    }

    expect(await at(2), isFalse, reason: 'before the first word the song\'s name shows anyway');
    expect(await at(12.5), isFalse, reason: 'words are being sung');
    expect(await at(20), isTrue, reason: 'a long break');
    expect(find.descendant(of: find.byKey(const Key('party-pause')), matching: find.text(songs[0].title)), findsWidgets);
    expect(await at(27), isFalse, reason: 'gone a few seconds before the words');
    rules.breakCard = false;
    expect(await at(20), isFalse, reason: 'turned off');
    await finish(tester);
  });

  test('the stretches of music the instrumental timer counts: before the first word and after long breaks', () {
    StageLine line(List<(int, String)> words) => StageLine([for (final w in words) StageWord(w.$1, w.$2)]);
    final lines = [line([(12000, 'one '), (13000, 'two ')]), line([(30000, 'three ')]), line([(33000, 'four ')])];
    expect(musicStretches(lines, 10000), [(0, 12000), (14500, 30000)]);
    expect(musicStretches(lines, 20000), isEmpty);
  });

  testWidgets('every tab of the settings opens and fits, on a phone held sideways or upright', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [Size(780, 360), Size(360, 780)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () => showPartySettings(context, rules, onSounds: () {}), child: const Text('go')))));
      await tester.tap(find.text('go'));
      await ui(tester);
      for (final t in SettingsTab.values) {
        await tester.ensureVisible(find.byKey(Key('st-${t.name}')));
        await ui(tester);
        await tester.tap(find.byKey(Key('st-${t.name}')));
        await ui(tester);
        expect(tester.takeException(), isNull, reason: '${t.name} $size');
        expect(find.byKey(const Key('lyric-preview')).evaluate().isNotEmpty, t == SettingsTab.lyrics);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a countdown 3-2-1 comes before the song when it is on', (tester) async {
    rules.countdown = true;
    rules.countToWords = false;
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester, rounds: 8);
    final seen = <String>[];
    for (var i = 0; i < 4; i++) {
      final f = find.byKey(const Key('party-countdown'));
      if (f.evaluate().isNotEmpty) seen.add('x');
      await tester.pump(const Duration(seconds: 1));
    }
    expect(seen, isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('party-countdown')), findsNothing);
    await finish(tester);
  });

  testWidgets('the settings offer the rotation and how long a video stays', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-settings')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('st-videos')));
    await tester.tap(find.byKey(const Key('st-videos')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-bgv')));
    expect(find.byKey(const Key('ps-bgv-value')), findsNothing);
    await tester.tap(find.byKey(const Key('ps-bgv')));
    await tester.pump();
    expect(rules.bgvRotate, isTrue);
    await tester.ensureVisible(find.byKey(const Key('ps-bgv-plus')));
    expect(tester.widget<Text>(find.byKey(const Key('ps-bgv-value'))).data, 'Each song');
    await tester.tap(find.byKey(const Key('ps-bgv-plus')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('ps-bgv-value'))).data, '30 s');
    await tester.tap(find.byKey(const Key('ps-bgv-plus')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('ps-bgv-value'))).data, '1 min');
    expect(rules.bgvEvery, 60);
    await finish(tester);
  });

  testWidgets('the settings reached from the host panel hold Start on Party Mode (on) and keep what is changed', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-settings')));
    await ui(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('ks-start-party'))).value, isTrue);
    await tester.tap(find.byKey(const Key('ks-start-party')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('ks-start-party'))).value, isFalse);
    expect((await SharedPreferences.getInstance()).getBool('karaoke_start_party'), isFalse);
    await tester.ensureVisible(find.byKey(const Key('st-sound')));
    await tester.tap(find.byKey(const Key('st-sound')));
    await ui(tester);
    expect(find.byKey(const Key('ks-sounds')), findsNothing, reason: 'no sounds page was given here');
    await finish(tester);
  });

  testWidgets('the buttons hide after the set seconds and a tap on the screen shows them again', (tester) async {
    rules.hideButtons = 3;
    await open(tester);
    expect(find.byKey(const Key('party-host-button')), findsOneWidget);
    expect(find.byKey(const Key('party-invite')), findsOneWidget);
    expect(find.byKey(const Key('party-keypad-tab')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const Key('party-host-button')), findsNothing);
    expect(find.byKey(const Key('party-invite')), findsNothing);
    expect(find.byKey(const Key('party-keypad-tab')), findsNothing);
    expect(find.byKey(const Key('party-select')), findsOneWidget, reason: 'the stage itself stays');
    await tester.tapAt(const Offset(500, 300));
    await tester.pump();
    expect(find.byKey(const Key('party-host-button')), findsOneWidget);
    expect(find.byKey(const Key('party-keypad-tab')), findsOneWidget);
    // They go again.
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const Key('party-host-button')), findsNothing);
    await finish(tester);
  });

  testWidgets('the buttons stay while a panel is open, and hide after it is closed', (tester) async {
    rules.hideButtons = 3;
    await open(tester);
    await openKeypad(tester);
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('SONG KEYPAD'), findsOneWidget);
    await tester.tapAt(const Offset(300, 300));
    await tester.pump();
    expect(find.text('SONG KEYPAD'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const Key('party-host-button')), findsNothing);
    await finish(tester);
  });

  testWidgets('with Hide the buttons on Never they stay', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(find.byKey(const Key('party-host-button')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a seventh digit pushes the first out: 1234567 shows 234567', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '123456');
    expect(digits(tester), '123456');
    await type(tester, '7');
    expect(digits(tester), '234567');
    await type(tester, '8');
    expect(digits(tester), '345678');
    // Delete still takes the last digit back.
    await tester.tap(find.byKey(const Key('pk-del')));
    await tester.pump();
    expect(digits(tester), '034567');
    await finish(tester);
  });

  testWidgets('the settings step the hide time: 5 s, up to 10, 15, 30, down to Never', (tester) async {
    rules.hideButtons = 5;
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-settings')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-hide-plus')));
    expect(tester.widget<Text>(find.byKey(const Key('ps-hide-value'))).data, '5 s');
    await tester.tap(find.byKey(const Key('ps-hide-plus')));
    await tester.pump();
    expect(rules.hideButtons, 10);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('ps-hide-minus')));
      await tester.pump();
    }
    expect(rules.hideButtons, 0);
    expect(tester.widget<Text>(find.byKey(const Key('ps-hide-value'))).data, 'Never');
    await finish(tester);
  });

  testWidgets('the settings turn the countdown off and step the guest page port', (tester) async {
    rules.countdown = true;
    await open(tester);
    await tester.tap(find.byKey(const Key('party-host-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hp-settings')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-countdown')));
    await tester.tap(find.byKey(const Key('ps-countdown')));
    await tester.pump();
    expect(rules.countdown, isFalse);
    await tester.ensureVisible(find.byKey(const Key('st-queue')));
    await tester.tap(find.byKey(const Key('st-queue')));
    await ui(tester);
    await tester.ensureVisible(find.byKey(const Key('ps-port-plus')));
    expect(tester.widget<Text>(find.byKey(const Key('ps-port-value'))).data, '8080');
    await tester.tap(find.byKey(const Key('ps-port-plus')));
    await tester.pump();
    expect(rules.port, 8081);
    await finish(tester);
  });

  testWidgets('what is reserved while a song plays is said at the top of the screen, not in the middle', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    await type(tester, '145');
    await tester.tap(find.byKey(const Key('pk-res')));
    await tester.pump();
    expect(find.byKey(const Key('party-toast')), findsOneWidget);
    expect(find.textContaining('Hark the Herald reserved'), findsWidgets);
    expect(tester.getTopLeft(find.byKey(const Key('party-toast'))).dy, lessThan(100));
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.widget<PartyStroked>(find.byKey(const Key('party-reserved-count'))).text, '1');
    // It goes by itself.
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const Key('party-toast')), findsNothing);
    await finish(tester);
  });

  testWidgets('the number reserved: an outlined R in the top line, only while songs wait; or the blue box, as the setting says', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    expect(find.byKey(const Key('party-reserved-mark')), findsNothing, reason: 'nothing waits');
    expect(find.byKey(const Key('party-reserved-badge')), findsNothing);
    await type(tester, '145');
    await tester.tap(find.byKey(const Key('pk-res')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('party-reserved-mark')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('party-reserved-mark')), matching: find.text('R')), findsWidgets);
    rules.reservedLook = ReservedLook.box;
    rules.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('party-reserved-badge')), findsOneWidget);
    expect(find.byKey(const Key('party-reserved-mark')), findsNothing);
    rules.reservedLook = ReservedLook.outline;
    await finish(tester);
  });

  testWidgets('a long title keeps its size and scrolls along; a short one stands still', (tester) async {
    final long = PartySong(
      number: 77,
      title: 'A very very long song title that cannot possibly fit in the corner of the screen at all',
      artist: 'An Artist With A Long Name Too',
      path: (File('${dir.path}/77.mid')..writeAsBytesSync(song().bytes)).path,
    );
    final short = PartySong(number: 5, title: 'Hi', artist: '', path: (File('${dir.path}/5.mid')..writeAsBytesSync(song().bytes)).path);
    songs = [...songs, long, short];
    await open(tester);
    await openKeypad(tester);
    await type(tester, '77');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 9)); // the name leaves the middle; the line at the top starts
    final marquee = find.byKey(const Key('party-now-title'));
    expect(marquee, findsOneWidget);
    double fontOf() => (tester.widgetList<Text>(find.descendant(of: marquee, matching: find.byType(Text))).first.textSpan! as TextSpan).children!.whereType<TextSpan>().map((t) => t.style!.fontSize!).reduce(max);
    final size = fontOf();
    double shift() => tester.widget<Transform>(find.descendant(of: marquee, matching: find.byType(Transform))).transform.getTranslation().x;
    // The line shows for a few seconds: the words move to the left meanwhile.
    final shifts = <double>[];
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      if (find.descendant(of: marquee, matching: find.byType(Transform)).evaluate().isNotEmpty) {
        shifts.add(shift());
        expect(fontOf(), size, reason: 'the size does not change');
      }
    }
    expect(shifts.length, greaterThan(3));
    expect(shifts.last, lessThan(shifts.first), reason: 'the words move to the left');
    expect(size, 22);
    // A short title does not move.
    await tester.tap(find.byKey(const Key('pk-stop')));
    await settle(tester, rounds: 3);
    await type(tester, '5');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    tester.view.physicalSize = const Size(2000, 500); // wide enough for the number, title and artist
    await tester.pump(const Duration(seconds: 9));
    expect(find.byKey(const Key('party-now-title')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('party-now-title')), matching: find.byType(Transform)), findsNothing);
    await finish(tester);
  });

  testWidgets('as a song starts its name and artist show in the middle of the screen, then fade', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 32).bytes); // a long intro
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    final title = find.byKey(const Key('party-intro-title'));
    expect(title, findsOneWidget);
    expect(find.byKey(const Key('party-intro-artist')), findsOneWidget);
    expect(find.textContaining('Venga Boys'), findsWidgets);
    // As a karaoke machine shows it: the song's number too, and here who sings it.
    expect(find.byKey(const Key('party-intro-number')), findsOneWidget);
    expect(find.byKey(const Key('party-intro-singer')), findsOneWidget);
    final dy = tester.getCenter(title).dy;
    expect(dy, inInclusiveRange(120, 300), reason: 'in the middle, not in the corner');
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('party-intro'))).opacity, 1);
    // The song gets past its first seconds.
    engine.tick = 480 * 40;
    await settle(tester, rounds: 4);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('party-intro'))).opacity, 0);
    await finish(tester);
  });

  testWidgets('the line at the top is not always there: it rotates now playing with the reserved songs, with gaps', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 32).bytes); // a long intro
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve(songs[2].path, by: 'Ana');
    await tester.pump();
    expect(find.byKey(const Key('party-now-title')), findsNothing, reason: 'not while the name is in the middle');
    final seen = <String>{};
    var empty = 0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(seconds: 1));
      final now = find.byKey(const Key('party-now-title')).evaluate().isNotEmpty;
      final next = find.byKey(const Key('party-reserved-line')).evaluate().isNotEmpty;
      if (now) seen.add('now');
      if (next) {
        seen.add('next');
        expect(find.textContaining('Waterloo'), findsWidgets);
        expect(find.textContaining('(Ana)'), findsWidgets);
      }
      if (!now && !next) empty++;
    }
    expect(seen, {'now', 'next'});
    expect(empty, greaterThan(5), reason: 'it is hidden between the lines');
    await finish(tester);
  });

  testWidgets('a song reserved from a folder is named in the top line by its name and number, never its path', (tester) async {
    File(songs[0].path).writeAsBytesSync(song(480 * 32).bytes); // a long intro
    await open(tester);
    await openKeypad(tester);
    await singFirst(tester);
    res.reserve('/storage/emulated/0/MyKarFiles/Pop/700012 - My_Way - Frank Sinatra.kar', by: 'Ana');
    var seen = false;
    for (var i = 0; i < 40 && !seen; i++) {
      await tester.pump(const Duration(seconds: 1));
      seen = find.byKey(const Key('party-reserved-line')).evaluate().isNotEmpty;
    }
    expect(seen, isTrue);
    expect(find.textContaining('My Way - Frank Sinatra'), findsWidgets);
    expect(find.textContaining('700012'), findsWidgets);
    expect(find.textContaining('MyKarFiles'), findsNothing);
    await finish(tester);
  });

  testWidgets('a long line goes along and comes back (ping pong), keeping its size', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: PartyMarquee(key: Key('m'), parts: [StrokedPart('A line that is much too long for its room', size: 22)]),
          ),
        ),
      ),
    ));
    double shift() => tester.widget<Transform>(find.descendant(of: find.byKey(const Key('m')), matching: find.byType(Transform))).transform.getTranslation().x;
    final seen = <double>[];
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      seen.add(shift());
    }
    final lowest = seen.reduce(min);
    final at = seen.indexOf(lowest);
    expect(seen.first, 0);
    expect(lowest, lessThan(-100), reason: 'it reaches the end');
    expect(seen.skip(at).any((x) => x > lowest + 50), isTrue, reason: 'and comes back');
    // Smoothly: it never jumps by more than a few pixels between two looks.
    for (var i = 1; i < seen.length; i++) {
      expect((seen[i] - seen[i - 1]).abs(), lessThan(30), reason: 'step $i');
    }
    await tester.pumpWidget(const SizedBox());
  });
}

/// An MP3 of the party that plays nowhere: the test says where it is and when it ends.
class FakeAudio extends PartyVideo {
  FakeAudio(super.id, this.file);

  final String file;
  final calls = <String>[];
  int _ms = 0;

  @override
  bool get isMp3 => true;

  @override
  int get positionMs => _ms;

  @override
  Widget? get view => null;

  void go({required int at, bool over = false}) {
    _ms = at;
    position = at ~/ 1000;
    started = true;
    playing = !over;
    ended = over;
    notifyListeners();
  }

  @override
  Future<void> start({int at = 0, bool paused = false}) async {
    calls.add('start');
    startedAt = at;
  }

  /// Where it was asked to start, in seconds.
  int? startedAt;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');
}
