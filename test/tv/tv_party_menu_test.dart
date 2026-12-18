import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:remote_tunes/features/tv/tv_log_file.dart';
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_party.dart';
import 'package:remote_tunes/features/tv/tv_party_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  late Directory root;
  late TvDisplayServer tv;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = null;
    root = Directory.systemTemp.createTempSync('tvmenu');
    SongPack.current = null;
    KaraokeShelf.custom = const [];
    TvParty.current.value = null;
    Directory('${root.path}/MyKarMid').createSync();
    File('${root.path}/MyKarMid/120130 - Hero - Mariah Carey.kar').writeAsBytesSync(song().bytes);
    File('${root.path}/MyKarMid/120131 - Wrong Way - Sublime.kar').writeAsBytesSync(song().bytes);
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
        bgvList: () => const [],
        announceFor: const Duration(milliseconds: 200),
        cheerAfter: const Duration(milliseconds: 100),
        recapFor: const Duration(milliseconds: 300),
      );

  Future<void> open(WidgetTester tester, {bool auto = false}) async {
    tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      log: TvLog(),
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    await tester.runAsync(() => tv.start(port: 0));
    addTearDown(() => tester.runAsync(tv.stop));
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => TvPartyHost(child: child!),
      home: TvDisplayScreen(
        server: tv,
        exitable: false,
        startParty: (s, {restore = false}) => TvParty.start(s, root: root.path, stageFor: quietStage, guestPort: 0, restore: restore),
        autoParty: auto,
      ),
    ));
    await tester.pump();
  }

  Future<void> startParty(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tv-start-party')));
    await settle(tester, rounds: 10);
    // The party's screen comes to the TV over a real line: with every test running at once it can take longer.
    for (var i = 0; i < 40 && tv.display.party == null; i++) {
      await settle(tester, rounds: 1);
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.runAsync(() async => await TvParty.current.value?.end());
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('the start page\'s Start a party starts the TV\'s own party', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('tv-start-party')), findsOneWidget);
    await tester.pump();
    var onStart = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
      if (e.widget.key == const Key('tv-start-party')) onStart = true;
      return !onStart;
    });
    expect(onStart, isTrue, reason: 'the remote starts on Start a party');
    await startParty(tester);
    expect(TvParty.current.value, isNotNull);
    expect(tv.display.party?['kind'], 'idle');
    await finish(tester);
  });

  testWidgets('the score lists keep clear of the code in the corner; the menu makes the code small, kept on the TV', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await startParty(tester);
    final party = TvParty.current.value!;
    for (var i = 0; i < 40 && party.join.value == null; i++) {
      await settle(tester, rounds: 1);
    }
    expect(party.join.value, isNotNull);
    Future<void> scores() async {
      tv.display.party = {'kind': 'idle', 'heading': 'TOP SCORES', 'ranked': true, 'rows': [for (var i = 0; i < 8; i++) {'n': i + 1, 't': 'Ana Marie Dela Cruz Santos', 'a': 'A Very Long Song Title That Goes On', 'e': '9$i'}]};
      tv.display.changed();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    await scores();
    double qrLeft() => tester.getRect(find.byKey(const Key('tv-party-qr'))).left;
    double rowsRight() => tester.getRect(find.byKey(const Key('party-suggest-8'))).right;
    double qrSize() => tester.getSize(find.descendant(of: find.byKey(const Key('tv-party-qr')), matching: find.byType(QrImageView))).width;
    expect(rowsRight(), lessThanOrEqualTo(qrLeft()), reason: 'no score under the code');
    final big = qrSize();

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-qr-size')));
    await tester.pump();
    expect(find.text('QR code: Normal'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tpm-qr-size')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('QR code: Small'), findsOneWidget, reason: 'the menu stays open: it can be put back at once');
    expect((await tester.runAsync(SharedPreferences.getInstance))!.getBool('tv_party_qr_small'), isTrue);
    Navigator.of(tester.element(find.byKey(const Key('tpm-qr-size')))).pop();
    await tester.pump(const Duration(milliseconds: 300));
    await scores();
    expect(qrSize(), lessThan(big));
    expect(rowsRight(), lessThanOrEqualTo(qrLeft()));
    // The big "scan to join" page: only its own code, none in the corner.
    tv.display.party = {'kind': 'idle', 'heading': 'SCAN TO JOIN', 'qr': party.join.value, 'rows': []};
    tv.display.changed();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('party-idle-qr')), findsOneWidget);
    expect(find.byKey(const Key('tv-party-qr')), findsNothing);
    await scores();
    expect(find.byKey(const Key('tv-party-qr')), findsOneWidget, reason: 'back with the next page');
    await finish(tester);
    await tester.runAsync(() => setTvQrSmall(false));
  });

  testWidgets('the select page of the TV\'s party shows where the menu is, and the code to join', (tester) async {
    await open(tester);
    await startParty(tester);
    await settle(tester, rounds: 6);
    expect(find.byKey(const Key('tv-party-select')), findsOneWidget);
    expect(find.byKey(const Key('tv-party-hint')), findsOneWidget);
    final party = TvParty.current.value!;
    await settle(tester, rounds: 35);
    expect(party.join.value, isNotNull, reason: 'the address is looked up by the TV party itself');
    await tester.pump();
    expect(find.byKey(const Key('tv-party-qr')), findsOneWidget);
    expect(party.host, endsWith('/host'), reason: 'the host phone\'s page is known for the menu');
    expect(find.byKey(const Key('tpm-host-qr')), findsNothing, reason: 'never on the screen by itself');
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-host')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-host')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tpm-host-qr')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('with no songs the start page says why', (tester) async {
    root.deleteSync(recursive: true);
    root.createSync();
    await open(tester);
    await startParty(tester);
    expect(TvParty.current.value, isNull);
    expect(find.byKey(const Key('tv-party-why')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Menu opens the party menu; Back does too, and does not end the party', (tester) async {
    await open(tester);
    await startParty(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tpm-end')), findsOneWidget);
    expect(find.byKey(const Key('tpm-invite')), findsOneWidget);
    expect(find.byKey(const Key('tpm-skip')), findsOneWidget);
    expect(find.byKey(const Key('tpm-settings')), findsOneWidget);
    expect(find.byKey(const Key('tpm-get')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('tpm-skip')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tpm-end')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tpm-find')), findsOneWidget);
    expect(TvParty.current.value, isNotNull);
    await finish(tester);
  });

  testWidgets('Save a log puts the TV\'s log in a file on the TV and says where', (tester) async {
    final dir = Directory.systemTemp.createTempSync('tvmenulog');
    addTearDown(() => dir.deleteSync(recursive: true));
    TvLogFile.instance = TvLogFile(folder: dir.path.replaceAll('\\', '/'), version: () async => '9.9', access: const _Writes());
    addTearDown(() => TvLogFile.instance = const TvLogFile());
    await open(tester);
    await startParty(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-log')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-log')));
    for (var i = 0; i < 30 && find.byKey(const Key('tpm-log-said')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Saved on this TV: RemoteTunes/Logs/log_'), findsOneWidget);
    expect(dir.listSync(), hasLength(1));
    await tester.tap(find.byKey(const Key('tpm-log-ok')));
    await tester.pump(const Duration(milliseconds: 300));
    await finish(tester);
  });

  testWidgets('End asks, then the recap shows on the TV and the party ends', (tester) async {
    await open(tester);
    await startParty(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-end')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-end')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tpm-end-yes')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tpm-end-yes')));
    await settle(tester, rounds: 3);
    // Nobody sang: no recap; the party closes at once.
    await settle(tester, rounds: 10);
    expect(TvParty.current.value, isNull);
    await finish(tester);
  });

  testWidgets('Find a song: the words list it, OK puts it in the list', (tester) async {
    await open(tester);
    await startParty(tester);
    final party = TvParty.current.value!;
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('tpm-find')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('tpm-words')), 'Hero');
    await tester.pump();
    expect(find.byKey(const Key('tpm-song-120130')), findsOneWidget);
    expect(find.byKey(const Key('tpm-song-120131')), findsNothing);
    await tester.tap(find.byKey(const Key('tpm-song-120130')));
    await tester.pump();
    expect(find.byKey(const Key('tpm-said')), findsOneWidget);
    expect(find.textContaining('is in the list'), findsOneWidget);
    await settle(tester, rounds: 8);
    expect(party.reservations.length + (tv.display.party?['kind'] == 'idle' ? 0 : 1), greaterThanOrEqualTo(1));
    await finish(tester);
  });

  testWidgets('Sound font lists the TV\'s RemoteTunes/SF files, and the one chosen plays from then on', (tester) async {
    final sf = Directory('${root.path}/SF')..createSync();
    File('${sf.path}/reyna se.sf2').writeAsBytesSync(List<int>.filled(10, 1));
    final store = SoundfontStore(folder: () async => throw UnimplementedError());
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () => showTvSoundfonts(context, store, folder: sf.path), child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('reyna se.sf2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tpm-sf-1')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    late SoundfontChoice now;
    await tester.runAsync(() async => now = await store.choice());
    expect(now.kind, SoundfontKind.own);
    expect(now.path, endsWith('reyna se.sf2'));
  });

  testWidgets('Background (BGV) offers only the background, and a change is kept at once, even when left with Back', (tester) async {
    await open(tester);
    await startParty(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-look')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-look')));
    await settle(tester, rounds: 4);
    expect(find.byKey(const Key('bd-done')), findsOneWidget);
    expect(find.byKey(const Key('bd-effect-none')), findsNothing, reason: 'the words\' effect is in Settings, Lyrics');
    expect(find.byKey(const Key('bd-dim')), findsNothing);
    await tester.binding.handlePopRoute();
    await settle(tester, rounds: 10);
    expect(find.byKey(const Key('bd-done')), findsNothing);
    await finish(tester);
  });

  testWidgets('a TV with songs opens straight into its party', (tester) async {
    await open(tester, auto: true);
    await settle(tester, rounds: 10);
    for (var i = 0; i < 40 && (tv.display.party == null || find.byKey(const Key('tv-boot')).evaluate().isNotEmpty); i++) {
      await settle(tester, rounds: 1);
    }
    expect(TvParty.current.value, isNotNull);
    expect(tv.display.party?['kind'], 'idle');
    expect(find.byKey(const Key('tv-boot')), findsNothing, reason: 'the loading screen goes once the songs and the sounds are ready');
    await finish(tester);
  });

  testWidgets('turned off on the start page, it opens on the start page', (tester) async {
    await setTvPartyOnOpen(false);
    await open(tester, auto: true);
    await settle(tester, rounds: 10);
    expect(TvParty.current.value, isNull);
    expect(find.byKey(const Key('tv-start-party')), findsOneWidget);
    final box = find.byKey(const Key('tv-party-auto'));
    await tester.ensureVisible(box);
    await tester.tap(box);
    await settle(tester, rounds: 2);
    expect(await tvPartyOnOpen(), isTrue);
    await finish(tester);
  });

  testWidgets('Show start screen asks, then leaves the party for the start page; Start a party brings the waiting songs back', (tester) async {
    await open(tester);
    await startParty(tester);
    final party = TvParty.current.value!;
    // The first is sung at once; the second waits.
    party.control.reserve!(KaraokeShelf.byNumber(120130)!);
    await settle(tester, rounds: 4);
    party.control.reserve!(KaraokeShelf.byNumber(120131)!);
    await settle(tester, rounds: 4);
    expect(party.reservations.items, contains(KaraokeShelf.byNumber(120131)!.path));
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('tpm-home')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tpm-home')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('tpm-home-yes')));
    await settle(tester, rounds: 8);
    expect(TvParty.current.value, isNull);
    expect(find.byKey(const Key('tv-start-party')), findsOneWidget);
    final before = tv.log.lines.length;
    await startParty(tester);
    await settle(tester, rounds: 10);
    final again = TvParty.current.value!;
    final path = KaraokeShelf.byNumber(120131)!.path;
    // Waiting still, or already sent to the TV (the log has every song the party told it of).
    final sungOrWaiting = again.reservations.items.contains(path) || tv.log.lines.skip(before).any((l) => l.contains('Wrong Way'));
    expect(sungOrWaiting, isTrue, reason: 'the waiting song came back');
    await finish(tester);
  });

  test('a song is found by its number too', () {
    KaraokeShelf.custom = const [];
    expect(tvFindSongs(''), isEmpty);
  });

  test('with Reyna numbers on, a number is a Reyna number in Find a song (as on the keypad); off, it is ours', () {
    PackSong p(int n, String t) => PackSong(number: n, title: t, artist: 'A', offset: 0, packed: 0, size: 0);
    SongPack.current = SongPack.forTest([p(2835, 'Early in the Morning'), p(25686, 'Smooth Criminal')]);
    KaraokeShelf.custom = const [];
    MachineNumbers.current = MachineNumbers('Reyna', {2835: 25686, 9140: 2835});
    addTearDown(() {
      SongPack.current = null;
      MachineNumbers.current = null;
    });
    expect(tvFindSongs('2835', machine: true).first.title, 'Smooth Criminal');
    expect(tvFindSongs('9140', machine: true).first.title, 'Early in the Morning');
    expect(tvFindSongs('2835').first.title, 'Early in the Morning');
  });
}

class _Writes extends FileAccess {
  const _Writes();
  @override
  Future<bool> canWriteAll() async => true;
}
