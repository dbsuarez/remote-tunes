import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/party_sounds_page.dart';
import 'package:remote_tunes/features/karaoke/score_sound.dart';
import 'package:remote_tunes/features/karaoke/sound_tidy.dart' show forgetSoundsTidied;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir, temp;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('sounds_');
    temp = Directory.systemTemp.createTempSync('sounds_temp_');
    soundsFolder = dir.path;
    soundTemp = () async => temp;
    soundAsset = (key) async => ByteData.sublistView(Uint8List.fromList(key.codeUnits));
    forgetSoundsTidied();
  });

  tearDown(() {
    soundsFolder = defaultSoundsFolder;
    soundAsset = rootBundle.load;
    dir.deleteSync(recursive: true);
    temp.deleteSync(recursive: true);
  });

  test('each score has its sound', () {
    expect([100, 99, 90, 89, 70, 69, 60, 59, 0].map(PartySound.after), [
      PartySound.perfect, PartySound.top, PartySound.top, PartySound.good, PartySound.good, //
      PartySound.fair, PartySound.fair, PartySound.low, PartySound.low,
    ]);
  });

  test('the app has its own six sounds', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final s in PartySound.values) {
      final data = await rootBundle.load('assets/score_sounds/${s.asset}.mp3');
      expect(data.lengthInBytes, greaterThan(10000), reason: s.name);
    }
  });

  test('the built-in sound plays at first, copied once into the app\'s own temp folder (never into RemoteTunes)', () async {
    final path = await PartySound.top.path();
    expect(path, '${temp.path}/party_fanfare.mp3');
    expect(File(path!).readAsStringSync(), 'assets/score_sounds/fanfare.mp3');
    expect(await cheerPathFor(40), '${temp.path}/party_tryagain.mp3');
    expect(dir.listSync(), isEmpty);
  });

  test('an own file, None, and an own file that is gone (the built-in one again)', () async {
    File('${dir.path}/mine.mp3').writeAsBytesSync([1]);
    await PartySound.good.choose('mine.mp3');
    await PartySound.low.choose(scoreSoundNone);
    await PartySound.top.choose('gone.mp3');
    expect(await cheerPathFor(80), '${dir.path}/mine.mp3');
    expect(await cheerPathFor(10), isNull);
    expect(await cheerPathFor(95), '${temp.path}/party_fanfare.mp3');
    expect(PartySound.labelOf('mine.mp3'), 'mine.mp3');
    expect(PartySound.labelOf('gone.mp3'), 'Built-in');
    expect(PartySound.labelOf(scoreSoundNone), 'None');
  });

  test('a file from anywhere is copied into RemoteTunes/Sounds under the sound\'s name; one there already is used as it is', () async {
    final elsewhere = Directory.systemTemp.createTempSync('dl_');
    addTearDown(() => elsewhere.deleteSync(recursive: true));
    File('${elsewhere.path}/Trumpets.MP3').writeAsBytesSync([1, 2]);
    expect(await addOwnSound(PartySound.top, '${elsewhere.path}/Trumpets.MP3'), '90 to 99.mp3');
    expect(File('${dir.path}/90 to 99.mp3').readAsBytesSync(), [1, 2]);
    expect(File('${elsewhere.path}/Trumpets.MP3').existsSync(), isTrue, reason: 'a copy: the file stays where it was');
    expect(await addOwnSound(PartySound.good, '${dir.path}/90 to 99.mp3'), '90 to 99.mp3');
    expect(ownSoundFiles(), ['90 to 99.mp3']);
  });

  group('the score stands on the drum roll', () {
    late Future<int?> Function(String) real;
    setUp(() => real = loudestAt);
    tearDown(() => loudestAt = real);

    test('the built-in drum roll\'s crash is known; an own one is looked at once and kept, again when it changes', () async {
      var asked = 0;
      loudestAt = (path) async {
        asked++;
        return 5100;
      };
      expect(await scoreSoundHitMs(), builtInDrumHitMs);
      expect(asked, 0);
      File('${dir.path}/roll.mp3').writeAsBytesSync([1]);
      await PartySound.drumRoll.choose('roll.mp3');
      expect(await scoreSoundHitMs(), 5100);
      expect(await scoreSoundHitMs(), 5100);
      expect(asked, 1, reason: 'kept: not read again');
      File('${dir.path}/roll.mp3').writeAsBytesSync([1, 2, 3]);
      expect(await scoreSoundHitMs(), 5100);
      expect(asked, 2, reason: 'the file changed');
      await PartySound.drumRoll.choose(scoreSoundNone);
      expect(await scoreSoundHitMs(), isNull);
    });

    test('With the drum roll is the usual way, and a choice of its own', () {
      final rules = PartyRules(reservations: KaraokeReservations());
      expect(rules.scoreCountMs, PartyRules.scoreWithDrum);
      expect(PartyRules.scoreCounts.first, PartyRules.scoreWithDrum);
    });
  });

  testWidgets('Karaoke settings > Party sounds: six sounds, built in at first; one set to None, one to a file from anywhere', (tester) async {
    final elsewhere = Directory.systemTemp.createTempSync('dl_');
    addTearDown(() => elsewhere.deleteSync(recursive: true));
    File('${elsewhere.path}/horns.wav').writeAsBytesSync([1]);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showPartySounds(context, pickFile: (_, title) async => '${elsewhere.path}/horns.wav'),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    for (final s in PartySound.values) {
      expect(find.byKey(Key('party-sound-${s.name}')), findsOneWidget);
    }
    expect(find.textContaining('Built-in'), findsNWidgets(6));
    await tester.tap(find.byKey(const Key('party-sound-low')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ps-none')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getString(PartySound.low.prefKey), scoreSoundNone);
    await tester.tap(find.byKey(const Key('party-sound-top')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ps-pick')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect((await SharedPreferences.getInstance()).getString(PartySound.top.prefKey), '90 to 99.wav');
    expect(File('${dir.path}/90 to 99.wav').existsSync(), isTrue);
    expect(find.text('90 to 99.wav'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
  });

  testWidgets('Karaoke settings open Party sounds', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => showPartySettings(context, PartyRules(reservations: KaraokeReservations())), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('st-sound')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('st-sound')));
    await tester.pump();
    final tile = find.byKey(const Key('ks-party-sounds'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(PartySoundsPage), findsOneWidget);
  });
}
