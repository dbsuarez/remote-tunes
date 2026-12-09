import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

/// A server that does not open a port (the real one is tested over real sockets in party_server_test.dart).
class _QuietServer extends PartyServer {
  _QuietServer(KaraokeReservations res, PartyRules rules)
      : super(reservations: res, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => ['192.168.1.20'], random: Random(1));

  @override
  Future<void> start({int wanted = 8080}) async {}
}

void main() {
  late FakeKaraokeEngine engine;
  late KaraokeReservations res;
  late PartyRules rules;
  late PartyServer server;
  late Directory dir;
  late List<PartySong> songs;
  var nowPlaying = <String?>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    engine = FakeKaraokeEngine();
    res = KaraokeReservations();
    rules = PartyRules(reservations: res, random: Random(4));
    server = _QuietServer(res, rules);
    nowPlaying = [];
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

  Future<void> open(WidgetTester tester, {Duration afterScore = const Duration(seconds: 9)}) async {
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

  testWidgets('with nothing playing it asks to select a song, with six zeros, the invite and the keypad tab', (tester) async {
    await open(tester);
    expect(find.text('Select a Song'), findsWidgets);
    expect(digits(tester), '000000');
    expect(find.text('Invite • 0'), findsOneWidget);
    expect(find.byKey(const Key('party-keypad-tab')), findsOneWidget);
    expect(find.byKey(const Key('pk-1')), findsNothing, reason: 'the keypad is closed until its tab is tapped');
    await finish(tester);
  });

  testWidgets('the keypad types a number and shows the song under it; RES reserves it under the host', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '145');
    expect(digits(tester), '000145');
    expect(find.text('Hark the Herald'), findsWidgets);
    expect(find.text('Christmas Song'), findsWidgets);
    await tester.tap(find.byKey(const Key('pk-res')));
    await tester.pump();
    expect(res.items, [songs[1].path]);
    expect(res.singerOf(songs[1].path), 'Host');
    expect(digits(tester), '000000', reason: 'the number is cleared');
    await type(tester, '999');
    expect(find.text('No song 999'), findsWidgets);
    await tester.tap(find.byKey(const Key('pk-del')));
    await tester.pump();
    expect(digits(tester), '000099');
    await finish(tester);
  });

  testWidgets('FIRST puts a song in front, and is locked when the settings do not allow it', (tester) async {
    res.reserve(songs[0].path, by: 'Ann');
    await open(tester);
    await openKeypad(tester);
    await type(tester, '21');
    await tester.tap(find.byKey(const Key('pk-first')));
    await tester.pump();
    expect(res.items, [songs[2].path, songs[0].path]);
    rules.allowFirst = false;
    rules.changed();
    await tester.pump();
    final first = tester.widget<InkWell>(find.byKey(const Key('pk-first')));
    expect(first.onTap, isNull);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await finish(tester);
  });

  testWidgets('PLAY sings the typed song: its name is on the screen, the guests are told, and the button reads PAUSE', (tester) async {
    await open(tester);
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    expect(engine.calls, contains('play'));
    expect(find.byKey(const Key('party-now-title')), findsOneWidget);
    expect(find.text('Boom Boom'), findsWidgets);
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

  testWidgets('a song that ends is scored, and the next reserved song follows (by the guest who reserved it)', (tester) async {
    res.reserve(songs[2].path, by: 'Ana');
    await open(tester, afterScore: const Duration(seconds: 1));
    await openKeypad(tester);
    await type(tester, '1');
    await tester.tap(find.byKey(const Key('pk-play')));
    await settle(tester);
    rules.vote('Ana', 90);
    rules.vote('Ben', 80);
    engine
      ..done = true
      ..playing = false
      ..tick = 4000;
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('party-result')), findsOneWidget);
    expect(find.byKey(const Key('party-score')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('party-score'))).data, '85');
    expect(tester.widget<Text>(find.byKey(const Key('party-tier'))).data, 'GREAT JOB');
    expect(find.textContaining('2 guest votes'), findsOneWidget);
    expect(nowPlaying.last, isNull, reason: 'between songs nothing is being sung');
    // After a moment Ana's song starts.
    engine
      ..done = false
      ..playing = true
      ..tick = 0;
    await settle(tester, rounds: 14);
    expect(rules.singerNow, 'Ana');
    expect(find.byKey(const Key('party-result')), findsNothing);
    expect(res.isEmpty, isTrue);
    expect(rules.singers['Host']!.sung, 1);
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
    await tester.pump();
    expect(res.items, [songs[2].path]);
    await tester.tap(find.byKey(const Key('hp-tab-queue')));
    await ui(tester);
    expect(find.text('Waterloo'), findsOneWidget);
    expect(find.byKey(const Key('hp-queue-0')), findsOneWidget);
    // The song is reserved once: a second tap is turned away by the rules.
    await tester.tap(find.byKey(const Key('hp-tab-songs')));
    await ui(tester);
    await tester.tap(find.byKey(const Key('hp-add-21')));
    await ui(tester);
    expect(find.textContaining('waiting already'), findsWidgets);
    expect(res.length, 1);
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
    await tester.tap(find.byKey(const Key('ps-mode-normal')));
    await ui(tester);
    expect(rules.mode, QueueMode.normal);
    expect(res.fair, isFalse);
    expect(tester.widget<Text>(find.byKey(const Key('ps-limit-value'))).data, '3');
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
    expect(find.text(server.room), findsOneWidget);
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
    res.reserve(songs[2].path, by: 'Ana');
    await open(tester);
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
}
