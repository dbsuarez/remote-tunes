import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/voice_numbers.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('rt_voice_');
    for (var d = 0; d <= 9; d++) {
      File('${dir.path}/$d.mp3').writeAsBytesSync([d]);
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String digitOf(String path) => path.split(RegExp(r'[\\/]')).last.split('.').first;

  test('each digit is said to its end, in the order typed (none cut off by the next)', () async {
    final said = <String>[];
    final playing = <Completer<void>>[];
    final voice = VoiceNumbers(folder: dir.path, playHere: (path) {
      said.add(digitOf(path));
      final c = Completer<void>();
      playing.add(c);
      return c.future;
    });
    unawaited(voice.speak('1'));
    unawaited(voice.speak('2'));
    unawaited(voice.speak('3'));
    await Future<void>.delayed(Duration.zero);
    expect(said, ['1'], reason: 'the next waits for this one to end');
    for (var i = 0; i < 3; i++) {
      playing[i].complete();
      await Future<void>.delayed(Duration.zero);
    }
    expect(said, ['1', '2', '3']);
  });

  test('typed fast (1 to 9 at once): at most three wait, so the voice is never far behind', () async {
    final said = <String>[];
    final playing = <Completer<void>>[];
    final voice = VoiceNumbers(folder: dir.path, playHere: (path) {
      said.add(digitOf(path));
      final c = Completer<void>();
      playing.add(c);
      return c.future;
    });
    for (var d = 1; d <= 9; d++) {
      unawaited(voice.speak('$d'));
    }
    for (var i = 0; i < 9; i++) {
      await Future<void>.delayed(Duration.zero);
      if (i < playing.length) playing[i].complete();
    }
    await Future<void>.delayed(Duration.zero);
    expect(said, ['1', '7', '8', '9']);
  });

  test('a digit with no file says nothing', () async {
    final said = <String>[];
    final voice = VoiceNumbers(folder: '${dir.path}/none', playHere: (path) async => said.add(path));
    await voice.speak('1');
    expect(said, isEmpty);
  });
}
