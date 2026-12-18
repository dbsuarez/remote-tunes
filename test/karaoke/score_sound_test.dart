import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/score_sound.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('score_');
    for (final n in ['b.mp3', 'A.wav', 'c.txt']) {
      File('${dir.path}/$n').writeAsBytesSync([1]);
    }
    scoreFolder = dir.path;
  });

  tearDown(() {
    scoreFolder = defaultScoreFolder;
    dir.deleteSync(recursive: true);
  });

  test('only sound files are listed, by name', () {
    expect(scoreSoundFiles(), ['A.wav', 'b.mp3']);
    expect(scoreSoundFiles('${dir.path}/nope'), isEmpty);
  });

  test('the first sound is the default; a named one, none, and a missing name fall back', () {
    expect(scoreSoundPath(''), '${dir.path}/A.wav');
    expect(scoreSoundPath('b.mp3'), '${dir.path}/b.mp3');
    expect(scoreSoundPath('gone.mp3'), '${dir.path}/A.wav');
    expect(scoreSoundPath(scoreSoundNone), isNull);
    scoreFolder = '${dir.path}/nope';
    expect(scoreSoundPath(''), isNull);
  });

  testWidgets('the Karaoke settings pick the score sound and keep it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => showPartySettings(context, PartyRules(reservations: KaraokeReservations())), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final tile = find.byKey(const Key('ks-score-sound'));
    await tester.ensureVisible(find.byKey(const Key('st-sound')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('st-sound')));
    await tester.pump();
    expect(find.textContaining('A.wav (first one)'), findsOneWidget);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('score-b.mp3')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
    expect((await SharedPreferences.getInstance()).getString(karaokeScoreSoundKey), 'b.mp3');
    expect(find.text('b.mp3'), findsOneWidget);
  });

  group('the sound after the score, by level', () {
    late Directory applause;

    setUp(() {
      applause = Directory.systemTemp.createTempSync('applause_');
      for (final n in ['perfect100.mp3', 'fanfare.mp3', 'applause.mp3', 'clap.mp3', 'tryagain.mp3']) {
        File('${applause.path}/$n').writeAsBytesSync([1]);
      }
      cheerFolder = applause.path;
    });

    tearDown(() {
      cheerFolder = defaultCheerFolder;
      applause.deleteSync(recursive: true);
    });

    test('each score has its level', () {
      expect([100, 99, 90, 89, 70, 69, 60, 59, 0].map((s) => CheerLevel.of(s)), [
        CheerLevel.perfect, CheerLevel.top, CheerLevel.top, CheerLevel.good, CheerLevel.good, //
        CheerLevel.fair, CheerLevel.fair, CheerLevel.low, CheerLevel.low,
      ]);
    });

    test('each level finds its sound by its name', () async {
      final a = applause.path;
      expect(await cheerPathFor(100), '$a/perfect100.mp3');
      expect(await cheerPathFor(95), '$a/fanfare.mp3');
      expect(await cheerPathFor(80), '$a/applause.mp3');
      expect(await cheerPathFor(65), '$a/clap.mp3');
      expect(await cheerPathFor(40), '$a/tryagain.mp3');
    });

    test('100 and 90 to 99 fall back to the level below; the others have none of their own', () async {
      final a = applause.path;
      File('$a/perfect100.mp3').deleteSync();
      File('$a/fanfare.mp3').deleteSync();
      File('$a/clap.mp3').deleteSync();
      File('$a/tryagain.mp3').deleteSync();
      expect(await cheerPathFor(100), '$a/applause.mp3');
      expect(await cheerPathFor(92), '$a/applause.mp3');
      expect(await cheerPathFor(65), isNull);
      expect(await cheerPathFor(30), isNull);
    });

    test('an old folder with one unnamed cheer still cheers 70 to 89 (and only that)', () async {
      for (final f in applause.listSync()) {
        f.deleteSync();
      }
      File('${applause.path}/crowd.wav').writeAsBytesSync([1]);
      expect(await cheerPathFor(75), '${applause.path}/crowd.wav');
      expect(await cheerPathFor(95), '${applause.path}/crowd.wav', reason: 'falls to the level below');
      expect(await cheerPathFor(65), isNull);
    });

    test('a hand pick or None wins over the name', () async {
      await CheerLevel.top.sounds.choose('clap.mp3');
      await CheerLevel.low.sounds.choose(scoreSoundNone);
      await CheerLevel.perfect.sounds.choose(scoreSoundNone);
      expect(await cheerPathFor(95), '${applause.path}/clap.mp3');
      expect(await cheerPathFor(10), isNull);
      expect(await cheerPathFor(100), isNull, reason: 'None is none, not the level below');
    });

    test('the drum roll is found by its name, in Score or else in Applause', () {
      File('${applause.path}/drumroll.mp3').writeAsBytesSync([1]);
      expect(scoreSounds.pathFor(''), '${applause.path}/drumroll.mp3');
      File('${dir.path}/zz_drum_roll.mp3').writeAsBytesSync([1]);
      expect(scoreSounds.pathFor(''), '${dir.path}/zz_drum_roll.mp3');
      expect(scoreSounds.pathFor('b.mp3'), '${dir.path}/b.mp3');
    });

    testWidgets('the Karaoke settings show and pick a sound for each level', (tester) async {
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
      final tile = find.byKey(const Key('ks-cheer-sound'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('100: perfect100.mp3'), findsOneWidget);
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('fanfare.mp3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cheer-level-top')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('score-none')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
      expect((await SharedPreferences.getInstance()).getString('karaoke_cheer_top'), scoreSoundNone);
      expect(find.text('None'), findsOneWidget);
    });
  });

  group('the score stands on the drum roll', () {
    late Future<int?> Function(String) real;
    setUp(() => real = loudestAt);
    tearDown(() => loudestAt = real);

    test('the crash is found once and kept, again only when the file changes', () async {
      var asked = 0;
      loudestAt = (path) async {
        asked++;
        return 4280;
      };
      await scoreSounds.choose('b.mp3');
      expect(await scoreSoundHitMs(), 4280);
      expect(await scoreSoundHitMs(), 4280);
      expect(asked, 1, reason: 'kept: not read again');
      File('${dir.path}/b.mp3').writeAsBytesSync([1, 2, 3]);
      expect(await scoreSoundHitMs(), 4280);
      expect(asked, 2, reason: 'the file changed');
    });

    test('no score sound, or one that cannot be read: no hit (and the unreadable one is not read again)', () async {
      var asked = 0;
      loudestAt = (path) async {
        asked++;
        return null;
      };
      expect(await scoreSoundHitMs(), isNull);
      expect(await scoreSoundHitMs(), isNull);
      expect(asked, 1);
      await scoreSounds.choose(scoreSoundNone);
      expect(await scoreSoundHitMs(), isNull);
      expect(asked, 1);
    });

    test('With the drum roll is the usual way, and a choice of its own', () {
      final rules = PartyRules(reservations: KaraokeReservations());
      expect(rules.scoreCountMs, PartyRules.scoreWithDrum);
      expect(PartyRules.scoreCounts.first, PartyRules.scoreWithDrum);
    });
  });
}

