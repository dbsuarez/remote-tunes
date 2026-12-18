import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/score_sound.dart';
import 'package:remote_tunes/features/karaoke/sound_tidy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;

  // A file the app's own sounds were made from (as the owner downloaded it): the test fakes one by its md5.
  setUp(() {
    root = Directory.systemTemp.createTempSync('rt_');
    scoreFolder = '${root.path}/Score';
    cheerFolder = '${root.path}/Applause';
    soundsFolder = '${root.path}/Sounds';
    Directory(scoreFolder).createSync();
    Directory(cheerFolder).createSync();
    forgetSoundsTidied();
  });

  tearDown(() {
    scoreFolder = defaultScoreFolder;
    cheerFolder = defaultCheerFolder;
    soundsFolder = defaultSoundsFolder;
    forgetSoundsTidied();
    root.deleteSync(recursive: true);
  });

  test('the built-in sounds come from the owner\'s downloads, by their md5', () {
    expect(builtInSources, hasLength(6));
    expect(md5.convert([1]).toString(), isNot(isIn(builtInSources)));
  });

  test('own sounds move to Sounds (names kept, a clash numbered), choices follow them, the old folders go, a note once', () async {
    File('$scoreFolder/KS5_fanfare_0.mp3').writeAsBytesSync([1]);
    File('$scoreFolder/notes.txt').writeAsStringSync('not a sound');
    File('$cheerFolder/crowd.wav').writeAsBytesSync([2]);
    File('$cheerFolder/boo.wav').writeAsBytesSync([3]);
    Directory(soundsFolder).createSync();
    File('$soundsFolder/crowd.wav').writeAsBytesSync([9]);
    SharedPreferences.setMockInitialValues({
      PartySound.drumRoll.prefKey: 'KS5_fanfare_0.mp3',
      PartySound.fair.prefKey: scoreSoundNone,
    });
    final note = await ensureSoundsTidied();
    expect(note, 'Sound files tidied: 3 moved to RemoteTunes/Sounds.');
    expect(Directory(soundsFolder).listSync().map((e) => e.uri.pathSegments.last).toSet(), {'KS5_fanfare_0.mp3', 'crowd.wav', 'crowd (2).wav', 'boo.wav'});
    expect(File('$soundsFolder/crowd.wav').readAsBytesSync(), [9], reason: 'nothing is written over');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PartySound.drumRoll.prefKey), 'KS5_fanfare_0.mp3');
    expect(prefs.getString(PartySound.good.prefKey), 'crowd (2).wav', reason: 'the old cheer: the first file no other level\'s');
    expect(prefs.getString(PartySound.low.prefKey), 'boo.wav', reason: 'it was found by its name');
    expect(prefs.getString(PartySound.fair.prefKey), scoreSoundNone);
    expect(prefs.getString(PartySound.top.prefKey), 'KS5_fanfare_0.mp3', reason: 'it played it by its name (from the other folder)');
    expect(prefs.getString(PartySound.perfect.prefKey), soundBuiltIn, reason: 'it had none: the app\'s own now');
    expect(Directory(cheerFolder).existsSync(), isFalse);
    expect(File('$scoreFolder/notes.txt').existsSync(), isTrue, reason: 'only sounds are touched; that folder stays');
    expect(await takeSoundsTidiedNote(), note);
    expect(await takeSoundsTidiedNote(), isNull, reason: 'once');
    forgetSoundsTidied();
    expect(await ensureSoundsTidied(), isNull, reason: 'done once for good');
  });

  test('the downloads the app\'s own sounds were made from are deleted; their levels play the app\'s own', () async {
    final fake = md5.convert([7]).toString();
    builtInSources.add(fake);
    addTearDown(() => builtInSources.remove(fake));
    File('$scoreFolder/drumroll.mp3').writeAsBytesSync([7]);
    File('$cheerFolder/fanfare.mp3').writeAsBytesSync([7]);
    File('$cheerFolder/mine.mp3').writeAsBytesSync([8]);
    SharedPreferences.setMockInitialValues({PartySound.top.prefKey: 'fanfare.mp3'});
    expect(await ensureSoundsTidied(), 'Sound files tidied: 2 removed (now built in), 1 moved to RemoteTunes/Sounds.');
    expect(Directory(scoreFolder).existsSync(), isFalse);
    expect(Directory(cheerFolder).existsSync(), isFalse);
    expect(Directory(soundsFolder).listSync().map((e) => e.uri.pathSegments.last), ['mine.mp3']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PartySound.top.prefKey), soundBuiltIn);
    expect(prefs.getString(PartySound.drumRoll.prefKey), soundBuiltIn);
    expect(prefs.getString(PartySound.good.prefKey), 'mine.mp3', reason: 'the old cheer was the first unnamed file');
  });

  test('nothing in the old folders: they go, quietly', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ensureSoundsTidied(), isNull);
    expect(Directory(scoreFolder).existsSync(), isFalse);
    expect(Directory(cheerFolder).existsSync(), isFalse);
    expect((await SharedPreferences.getInstance()).getBool(soundsTidiedKey), isTrue);
  });

  test('without the phone\'s files (no permission yet): it waits for another time', () async {
    SharedPreferences.setMockInitialValues({});
    scoreFolder = '${root.path}/nope/Score';
    cheerFolder = '${root.path}/nope/Applause';
    expect(await ensureSoundsTidied(), isNull);
    expect((await SharedPreferences.getInstance()).getBool(soundsTidiedKey), isNull);
  });
}
