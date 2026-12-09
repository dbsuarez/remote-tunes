import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/audio/audio_format.dart';

/// An MP3 of ten seconds as converters write one: an ID3 tag, a first frame marked 64 kbps that holds the index
/// (`Xing` for a variable bitrate, `Info` for a constant one), and [audio] bytes of sound in all.
Uint8List mp3(String marker, {int audio = 280000}) {
  const frames = 383; // 383 frames of 1152 samples at 44.1 kHz = 10 s
  List<int> four(int n) => [n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255];
  const tag = 2000;
  final out = Uint8List(10 + tag + audio);
  out.setAll(0, [0x49, 0x44, 0x33, 3, 0, 0, 0, 0, tag >> 7, tag & 127]);
  out.setAll(10 + tag, [0xFF, 0xFB, 0x50, 0x00]);
  out.setAll(10 + tag + 36, [...marker.codeUnits, ...four(3), ...four(frames), ...four(audio)]);
  return out;
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('format'));
  tearDown(() => dir.delete(recursive: true));

  Future<String?> describe(Uint8List bytes) async {
    final f = File('${dir.path}/song.mp3')..writeAsBytesSync(bytes);
    return AudioFormatReader().describe(f.path);
  }

  test('a variable bitrate shows its average, not the 64 kbps of the index in front', () async {
    expect(await describe(mp3('Xing')), '44.1 kHz · 224 kbps · MP3');
  });

  test('a constant bitrate is left as the file says', () async {
    expect(await describe(mp3('Info')), '44.1 kHz · 64 kbps · MP3');
  });
}
