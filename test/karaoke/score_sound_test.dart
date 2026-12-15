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
}
