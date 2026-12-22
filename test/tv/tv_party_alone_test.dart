import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_prefs.dart' show karaokeTvBgvKey;
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
import 'package:remote_tunes/features/karaoke/last_queue.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/shell/launcher_shortcuts.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_party.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  late Directory root;
  late TvDisplayServer tv;
  late FakeKaraokeEngine sound;
  late List<List<String>> saved;
  var bgvs = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = null;
    root = Directory.systemTemp.createTempSync('tvparty');
    SongPack.current = null;
    KaraokeShelf.custom = const [];
    TvParty.current.value = null;
    bgvs = [];
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows keeps a file open a moment
    }
  });

  Future<void> settle(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> withTv(WidgetTester tester) async {
    sound = FakeKaraokeEngine();
    saved = [];
    tv = TvDisplayServer(
      engine: sound,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      log: TvLog(),
      onTokens: (t) => saved.add([...t]),
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    await tester.runAsync(() => tv.start(port: 0));
    addTearDown(() => tester.runAsync(tv.stop));
  }

  void someSongs() {
    Directory('${root.path}/MyKarMid').createSync();
    File('${root.path}/MyKarMid/120130 - Wrong Way - Sublime.kar').writeAsBytesSync(song().bytes);
  }

  PartyStageScreen quietStage(TvPartyParts p) => PartyStageScreen(
        headless: true,
        control: p.control,
        onClose: p.onClose,
        engine: FakeKaraokeEngine(),
        store: p.store,
        reservations: p.reservations,
        rules: p.rules..getReady = false,
        server: p.server,
        port: 0,
        songs: p.songs,
        linkedTv: p.linkedTv,
        onNow: p.onNow,
        speakDigit: (_) {},
        playScore: () async {},
        speak: (_) async {},
        playCheer: (_) async {},
        bgvList: () => bgvs,
        announceFor: const Duration(milliseconds: 200),
        cheerAfter: const Duration(milliseconds: 100),
      );

  Future<String?> start(WidgetTester tester) async {
    String? why;
    await tester.runAsync(() async => why = await TvParty.start(tv, root: root.path, stageFor: quietStage, guestPort: 0));
    await tester.pumpWidget(const MaterialApp(home: TvPartyHost(child: SizedBox())));
    await settle(tester, rounds: 6);
    return why;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.runAsync(() async => await TvParty.current.value?.end());
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('with no songs it says why and does not start', (tester) async {
    await withTv(tester);
    final why = await start(tester);
    expect(why, 'No songs on this TV yet. Get songs from the internet (below), or copy them from a phone.');
    expect(TvParty.current.value, isNull);
    expect(tv.display.phone, isNull, reason: 'the TV did not link to itself');
  });

  testWidgets('it starts: the TV shows the party select page and the guest server runs', (tester) async {
    someSongs();
    await withTv(tester);
    expect(await start(tester), isNull);
    final party = TvParty.current.value;
    expect(party, isNotNull);
    expect(tv.display.phone, TvDisplayServer.selfName);
    expect(tv.display.party?['kind'], 'idle');
    expect(party!.control.reserve, isNotNull, reason: 'the stage runs');
    expect(find.byKey(const Key('tv-party-stage')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('its MP3s: the files of RemoteTunes/MP3s and the folders in it', (tester) async {
    someSongs();
    File('${root.path}/MP3s/OPM/6cyclemind - Sandalan.mp3').createSync(recursive: true);
    await withTv(tester);
    PartyServer? guests;
    await tester.runAsync(() async => await TvParty.start(tv, root: root.path, stageFor: (p) => quietStage((guests = p.server, p).$2), guestPort: 0));
    await tester.pumpWidget(const MaterialApp(home: TvPartyHost(child: SizedBox())));
    await settle(tester, rounds: 6);
    expect([for (final s in guests!.mp3!.list().songs) '${s.artist} - ${s.title}'], ['6cyclemind - Sandalan']);
    await finish(tester);
  });

  testWidgets('pressed twice while it starts: one party, one link', (tester) async {
    someSongs();
    await withTv(tester);
    late List<String?> both;
    await tester.runAsync(() async => both = await Future.wait([
          TvParty.start(tv, root: root.path, stageFor: quietStage, guestPort: 0),
          TvParty.start(tv, root: root.path, stageFor: quietStage, guestPort: 0),
        ]));
    expect(both, [null, null]);
    await tester.pumpWidget(const MaterialApp(home: TvPartyHost(child: SizedBox())));
    await settle(tester, rounds: 6);
    expect(TvParty.current.value, isNotNull);
    expect(tv.log.lines.where((l) => l.contains('a phone connected')).length, 1);
    await finish(tester);
  });

  testWidgets('a party after a party: no pass is saved for the TV\'s own link', (tester) async {
    someSongs();
    await withTv(tester);
    await start(tester);
    await tester.runAsync(() async => await TvParty.current.value!.end());
    await settle(tester, rounds: 4);
    await start(tester);
    expect(TvParty.current.value, isNotNull);
    expect(saved, isEmpty, reason: 'nothing piles up in the saved passes');
    late TvKaraokeEngine phone;
    await tester.runAsync(() async => phone = await TvKaraokeEngine.connect('127.0.0.1', tv.port, phoneName: 'Phone', pin: '1234'));
    await settle(tester, rounds: 6);
    expect(saved.length, 1, reason: 'a real phone is still given a pass that is kept');
    await tester.runAsync(phone.release);
    await finish(tester);
  });

  testWidgets('the guests\' page and the host\'s page are known as soon as the party has started', (tester) async {
    someSongs();
    await withTv(tester);
    late String? why;
    await tester.runAsync(() async => why = await TvParty.start(tv, root: root.path, stageFor: quietStage, guestPort: 0));
    expect(why, isNull);
    final party = TvParty.current.value!;
    expect(party.host, endsWith('/host'));
    expect(party.join.value, isNotNull);
    await tester.pumpWidget(const MaterialApp(home: TvPartyHost(child: SizedBox())));
    await settle(tester, rounds: 4);
    await finish(tester);
  });

  testWidgets('the party over (its recap closed or counted down): the app closes, unless set to go back to the start screen; the host page takes given lists', (tester) async {
    someSongs();
    await withTv(tester);
    var left = 0;
    final was = leaveTheApp;
    leaveTheApp = () async => left++;
    addTearDown(() => leaveTheApp = was);
    await start(tester);
    final party = TvParty.current.value!;
    expect(party.rules.closeAppAfter, isTrue);
    await tester.runAsync(() async => await party.finish());
    expect(left, 1);
    expect(TvParty.current.value, isNull);

    await start(tester);
    final again = TvParty.current.value!;
    again.rules.closeAppAfter = false;
    await tester.runAsync(() async => await again.finish());
    expect(left, 1, reason: 'back to the start screen');
    await finish(tester);
  });

  testWidgets('the guests see it called Aaliyah-oke until it is named', (tester) async {
    someSongs();
    await withTv(tester);
    await start(tester);
    expect(TvParty.current.value!.rules.partyName, 'Aaliyah-oke');
    await finish(tester);
  });

  testWidgets('a song reserved from the menu plays on this TV', (tester) async {
    someSongs();
    await withTv(tester);
    await start(tester);
    final party = TvParty.current.value!;
    expect(party.control.reserve!(KaraokeShelf.byNumber(120130)!), isTrue);
    await settle(tester, rounds: 70);
    expect(sound.calls, contains('play'));
    // The host's page (and the guests') shows who is singing, not "Nobody is singing".
    final host = Uri.parse(party.host!);
    late Map<String, dynamic> state;
    await tester.runAsync(() async {
      final client = HttpClient();
      // The plain address: the passkey (000000 at first) gives this party's code and key, as the host's page does.
      final login = await client.postUrl(host.replace(host: '127.0.0.1', path: '/api/hlogin'));
      login.headers.contentType = ContentType.json;
      login.write(jsonEncode({'pass': '000000'}));
      final got = jsonDecode(await (await login.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
      final res = await (await client.getUrl(host.replace(host: '127.0.0.1', path: '/api/hstate', queryParameters: {'r': got['r'], 'k': got['k']}))).close();
      state = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      client.close(force: true);
    });
    expect(state['now']?['title'], 'Wrong Way - Sublime');
    await finish(tester);
  });

  for (final sendOff in [false, true]) {
  testWidgets('the background videos take turns: another one behind each song (set to change every song)${sendOff ? ', with "Background on the TV" off (that is for a phone)' : ''}', (tester) async {
    if (sendOff) SharedPreferences.setMockInitialValues({karaokeTvBgvKey: false});
    someSongs();
    File('${root.path}/MyKarMid/120131 - Santeria - Sublime.kar').writeAsBytesSync(song().bytes);
    File('${root.path}/MyKarMid/120132 - Doin Time - Sublime.kar').writeAsBytesSync(song().bytes);
    Directory('${root.path}/BGV').createSync();
    bgvs = [for (var i = 1; i <= 5; i++) (File('${root.path}/BGV/v$i.mp4')..writeAsStringSync('video $i')).path];
    await withTv(tester);
    await start(tester);
    final party = TvParty.current.value!;
    party.rules
      ..bgvRotate = true
      ..bgvEvery = 0;
    final seen = <String?>[];
    for (final n in [120130, 120131, 120132]) {
      expect(party.control.reserve!(KaraokeShelf.byNumber(n)!), isTrue);
    }
    for (var song = 1; song <= 3; song++) {
      final plays = sound.calls.where((c) => c == 'play').length;
      for (var i = 0; i < 400 && sound.calls.where((c) => c == 'play').length == plays; i++) {
        await settle(tester, rounds: 1);
      }
      expect(sound.calls.where((c) => c == 'play').length, plays + 1, reason: 'song $song plays');
      await settle(tester, rounds: 20);
      seen.add(tv.display.bgv);
      sound
        ..done = true
        ..playing = false;
      await settle(tester, rounds: 10);
      sound.done = false;
    }
    expect(seen.every((b) => b != null && bgvs.contains(b)), isTrue, reason: '$seen');
    expect(seen[1], isNot(seen[0]), reason: 'another behind the second song: $seen');
    expect(seen[2], isNot(seen[1]), reason: 'and the third: $seen');
    await finish(tester);
  });
  }

  testWidgets('a phone that connects ends the TV party, and the waiting list is kept', (tester) async {
    someSongs();
    await withTv(tester);
    await start(tester);
    final party = TvParty.current.value!;
    final s = KaraokeShelf.byNumber(120130)!;
    party.control.reserve!(PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path));
    party.control.reserve!(PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path));
    await settle(tester, rounds: 4);
    late TvKaraokeEngine phone;
    await tester.runAsync(() async => phone = await TvKaraokeEngine.connect('127.0.0.1', tv.port, phoneName: 'Phone', pin: '1234'));
    await settle(tester, rounds: 10);
    expect(TvParty.current.value, isNull);
    expect(tv.display.phone, 'Phone');
    KeptQueue? kept;
    await tester.runAsync(() async => kept = await LastQueue.read());
    expect(kept, isNotNull);
    await tester.runAsync(phone.release);
    await finish(tester);
  });

  test('the shelf finds a song by number and by words', () async {
    KaraokeShelf.custom = [PartySong(number: 120130, title: 'Wrong Way - Sublime', artist: '', path: '/x.kar')];
    expect(KaraokeShelf.byNumber(120130)?.path, '/x.kar');
    expect(KaraokeShelf.byNumber(5), isNull);
    expect(KaraokeShelf.search('wrong sub', 5).single.number, 120130);
    expect(KaraokeShelf.search('', 5), isEmpty);
    expect(Random(1).nextInt(2), isNotNull);
  });
}
