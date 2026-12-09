import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';

/// A tiny format 1 file: a tempo track and one note track, with the given meta events (tick, type, text) in the second.
Uint8List smf({int ppq = 480, List<(int, int, String)> metas = const [], int note = 60, int channel = 0}) {
  List<int> vlq(int v) {
    final out = [v & 0x7f];
    v >>= 7;
    while (v > 0) {
      out.insert(0, (v & 0x7f) | 0x80);
      v >>= 7;
    }
    return out;
  }

  List<int> track(List<int> body) => [...'MTrk'.codeUnits, 0, 0, (body.length >> 8) & 255, body.length & 255, ...body];
  final tempo = [0, 0xFF, 0x51, 3, 0x07, 0xA1, 0x20, 0, 0xFF, 0x2F, 0];
  final body = <int>[];
  var last = 0;
  for (final (tick, type, text) in metas) {
    body
      ..addAll(vlq(tick - last))
      ..addAll([0xFF, type, text.length])
      ..addAll(text.codeUnits);
    last = tick;
  }
  body
    ..addAll(vlq(0))
    ..addAll([0x90 | channel, note, 100])
    ..addAll(vlq(480))
    ..addAll([0x80 | channel, note, 0])
    ..addAll([0, 0xFF, 0x2F, 0]);
  return Uint8List.fromList([
    ...'MThd'.codeUnits, 0, 0, 0, 6, 0, 1, 0, 2, ppq >> 8, ppq & 255,
    ...track(tempo),
    ...track(body),
  ]);
}

void main() {
  tagsTests();
  test('words come from Lyric events, a / starts a new line, and the tempo gives the seconds', () {
    final f = MidiFile.parse(smf(metas: [
      for (var i = 0; i < 4; i++) (i * 100, 5, i == 0 ? 'Hel' : 'lo '),
      (400, 5, '/Next'),
      (500, 5, ' line'),
      (600, 5, 'x'),
      (700, 5, 'y'),
      (800, 5, 'z'),
    ]));
    expect(f.hasLyrics, isTrue);
    expect(f.lines.map((l) => l.text), ['Hello lo lo ', 'Next linexyz']);
    expect(f.lines.first.words.first.tick, 0);
    expect(f.ppq, 480);
    expect(f.tempos.first, (0, 500000), reason: '120 beats a minute');
    expect(f.secondsAt(960), closeTo(1.0, 1e-9));
  });

  test('a .kar keeps its words in the text events, the @ lines are the title and are not words', () {
    final f = MidiFile.parse(smf(metas: [
      (0, 1, '@KMIDI KARAOKE FILE'),
      (0, 1, '@LENGL'),
      (0, 1, '@TA Song'),
      (0, 1, '@TA Singer'),
      for (var i = 0; i < 10; i++) (480 + i * 10, 1, i == 5 ? r'\Five' : 'w$i'),
    ]));
    expect(f.title, 'A Song');
    expect(f.artist, 'A Singer');
    expect(f.lines.map((l) => l.text), ['w0w1w2w3w4', 'Fivew6w7w8w9']);
  });

  test('a file with phonetic Lyric events and real words in text events shows the real words', () {
    const phonemes = ['DHUX', 'mUWd', 'IHz', 'rAYt', 'DHUX', 'spER', 'IHts', 'UXp', 'wIR', 'hIR'];
    final f = MidiFile.parse(smf(metas: [
      (0, 1, '@KMIDI KARAOKE FILE'),
      for (var i = 0; i < phonemes.length; i++) (480 + i * 10, 5, phonemes[i]),
      for (var i = 0; i < 10; i++) (480 + i * 10, 1, i == 0 ? r'\The' : i == 5 ? '/mood' : ' w$i'),
    ]));
    expect(f.lines.map((l) => l.text).join(' '), isNot(contains('mUWd')));
    expect(f.lines.first.text, startsWith('The'));
  });

  test('ordinary Lyric events with a few capitals are not taken for phonetic ones', () {
    final f = MidiFile.parse(smf(metas: [
      for (var i = 0; i < 10; i++) (480 + i * 10, 5, i % 5 == 0 ? 'Hello' : 'world'),
      for (var i = 0; i < 10; i++) (480 + i * 10, 1, 'x$i'),
    ]));
    expect(f.lines.first.text, contains('Hello'));
  });

  test('moving the key shifts the notes but not the drums, and 0 gives the same file', () {
    final f = MidiFile.parse(smf(note: 60));
    final up = MidiFile.parse(f.transposed(2));
    expect(f.transposed(0), same(f.bytes));
    expect(up.bytes.where((b) => b == 62).length, greaterThan(0));
    expect(f.transposed(-2).where((b) => b == 58).length, 2, reason: 'the note on and the note off');
    final drum = MidiFile.parse(smf(note: 36, channel: 9));
    expect(drum.transposed(5), drum.bytes, reason: 'drums stay');
    expect(MidiFile.parse(smf(note: 126)).transposed(5).contains(127), isTrue, reason: 'kept within 127');
  });

  test('what is not a MIDI file, or has no music, is refused with a plain reason', () {
    expect(() => MidiFile.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<MidiFormatException>()));
    expect(() => MidiFile.parse(Uint8List.fromList('MThd'.codeUnits + List.filled(20, 0))), throwsA(isA<MidiFormatException>()));
  });

  final dir = Directory('docs/ambiance/for-app/karaoke');
  final present = dir.existsSync();
  test('every file of the real karaoke folder is read (or a very few are refused with a reason)', () {
    final files = [for (final f in dir.listSync(recursive: true).whereType<File>()) if (RegExp(r'\.(mid|kar)$', caseSensitive: false).hasMatch(f.path)) f];
    var read = 0, words = 0;
    final refused = <String>[];
    for (final f in files) {
      try {
        final m = MidiFile.parse(f.readAsBytesSync());
        read++;
        if (m.hasLyrics) words++;
        expect(m.totalSeconds, greaterThan(5), reason: f.path);
        expect(m.transposed(-3).length, m.bytes.length);
        // Writing a name keeps the words, the length and the timing of every real file.
        final t = MidiFile.parse(m.withTags(title: 'Changed', artist: 'Someone'));
        expect(t.title, 'Changed', reason: f.path);
        expect(t.artist, 'Someone', reason: f.path);
        expect(t.lines.map((l) => l.text).toList(), m.lines.map((l) => l.text).toList(), reason: f.path);
        expect(t.totalTicks, m.totalTicks, reason: f.path);
      } on MidiFormatException catch (e) {
        refused.add('${f.uri.pathSegments.last}: ${e.message}');
      }
    }
    // ignore: avoid_print
    print('read $read of ${files.length}, with words $words; refused: $refused');
    expect(files.length, greaterThan(300));
    expect(read, greaterThanOrEqualTo(files.length - 3));
    expect(words, greaterThanOrEqualTo(read - 5));
  }, skip: present ? false : 'the karaoke files are not in this checkout');
}

void tagsTests() {
  group('title and artist written into the file', () {
    // Words are in the Lyric events; the @T lines come first in the same track.
    Uint8List withLines(List<String> at) => smf(metas: [
          for (final t in at) (0, 1, t),
          for (var i = 0; i < 8; i++) (100 + i * 10, 5, 'la '),
        ]);

    test('the @T lines are replaced; the music and the words stay', () {
      final f = MidiFile.parse(withLines(['@KMIDI KARAOKE FILE', '@TOld title', '@TOld artist', '@TKaraoke']));
      final out = MidiFile.parse(f.withTags(title: 'New title', artist: 'New artist'));
      expect(out.title, 'New title');
      expect(out.artist, 'New artist');
      expect(out.lines.map((l) => l.text), f.lines.map((l) => l.text));
      expect(out.totalTicks, f.totalTicks);
      expect(out.secondsAt(480), f.secondsAt(480));
    });

    test('a file with no @T lines gets them, after the @ lines at the start', () {
      final f = MidiFile.parse(withLines(['@KMIDI KARAOKE FILE']));
      final out = MidiFile.parse(f.withTags(title: 'Song', artist: 'Band'));
      expect(out.title, 'Song');
      expect(out.artist, 'Band');
      expect(out.lines.map((l) => l.text), f.lines.map((l) => l.text));
    });

    test('a file with nothing at all gets them too, and an empty artist is left out', () {
      final f = MidiFile.parse(smf(metas: [for (var i = 0; i < 8; i++) (i * 10, 5, 'la ')]));
      final out = MidiFile.parse(f.withTags(title: 'Only title', artist: ''), fallbackTitle: 'x');
      expect(out.title, 'Only title');
      expect(out.artist, '');
    });

    test('it can be done twice, and letters outside ASCII are kept', () {
      final f = MidiFile.parse(withLines(['@TOld']));
      final once = MidiFile.parse(f.withTags(title: 'Señorita', artist: 'Ñandú'));
      final twice = MidiFile.parse(once.withTags(title: 'Señorita 2', artist: 'Ñandú'));
      expect(twice.title, 'Señorita 2');
      expect(twice.artist, 'Ñandú');
    });
  });
}
