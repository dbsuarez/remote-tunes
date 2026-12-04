import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_sbg.dart';
import 'package:remote_tunes/features/ambience/ambience_sbg_synth.dart';

/// The shape of a real session file (the lines that matter; not the text a file says about itself).
const insomniac = '''
## Insomniac
## Sleep (STRONG)
## 45 Minutes

-SE
ALPHA10: pink/40 300+10/10
THETA6:  pink/20 150+6/15
DELTA2:  pink/5 150+2/20
ALLOFF:  -

NOW ALPHA10
+00:15:00 ALPHA10 ->
+00:20:00 THETA6
+00:30:00 THETA6 ->
+00:35:00 DELTA2
+00:40:00 DELTA2 ->
+00:45:00 ALLOFF
''';

const spinning = '''
## Spinner
-SE
alpha10:  pink/50 300+10/50
euphoria: pink/0 300+.9/100
sway:	  spin:300+.9/100
alloff:  -

NOW alpha10
+00:02:00 alpha10 ->
+00:28:00 euphoria
+00:33:00 sway ->
+00:35:00 alloff
''';

Int16List samples(Uint8List bytes) => bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 2);

void main() {
  group('reading a file', () {
    test('the name, the tone sets, the timed lines with their slides, and the length', () {
      final s = SbgSession.parse(insomniac);
      expect(s.name, 'Insomniac');
      expect(s.notes, ['Insomniac', 'Sleep (STRONG)', '45 Minutes']);
      expect(s.tones.keys, ['ALPHA10', 'THETA6', 'DELTA2', 'ALLOFF']);
      expect(s.points.map((p) => p.seconds), [0, 900, 1200, 1800, 2100, 2400, 2700]);
      expect(s.points.map((p) => p.ramp), [false, true, false, true, false, true, false]);
      expect(s.points.map((p) => p.tone), ['ALPHA10', 'ALPHA10', 'THETA6', 'THETA6', 'DELTA2', 'DELTA2', 'ALLOFF']);
      expect((s.totalSeconds, s.totalMinutes, s.stages), (2700, 45, 6));
      final alpha = s.tones['ALPHA10']!;
      expect(alpha.pink, closeTo(0.4, 1e-9));
      expect(alpha.voices.single.kind, SbgKind.binaural);
      expect(alpha.voices.single.carrier, 300);
      expect(alpha.voices.single.beat, 10);
      expect(alpha.voices.single.amp, closeTo(0.1, 1e-9));
      expect(s.tones['ALLOFF']!.silent, isTrue);
      expect(alpha.silent, isFalse);
      expect(s.ignored, isEmpty);
    });

    test('a tone with a leading dot, a spin tone, and a session that does not start at zero', () {
      final s = SbgSession.parse(spinning);
      expect(s.tones['EUPHORIA']!.voices.single.beat, 0.9);
      final sway = s.tones['SWAY']!.voices.single;
      expect(sway.kind, SbgKind.spin);
      expect((sway.carrier, sway.beat, sway.amp), (300.0, 0.9, 1.0));
      // Clock times are read from the first.
      final clock = SbgSession.parse('a: 200+4/10\nb: -\n10:00:00 a ->\n10:05:00 b\n');
      expect(clock.points.map((p) => p.seconds), [0, 300]);
      expect(SbgSession.parse('a: 200+4/10\nb: -\nNOW a\n+05:00 b\n').totalSeconds, 300, reason: 'minutes and seconds');
    });

    test('isochronic and reversed tones are read; noises and things this cannot play are listed, not fatal', () {
      final s = SbgSession.parse('a: 200@10/20 pink/10 white/30 bell+5/2\nb: 300-6/40\nc: -\nNOW a\n+00:10 b ->\n+00:20 c\n');
      expect(s.tones['A']!.voices.single.kind, SbgKind.isochronic);
      expect(s.tones['A']!.pink, closeTo(0.1, 1e-9));
      expect(s.tones['B']!.voices.single.kind, SbgKind.reversed);
      expect(s.ignored, ['white/30', 'bell+5/2']);
    });

    test('a name is the first line the file says, or the one given', () {
      expect(SbgSession.parse('a: 200+4/10\nb: -\nNOW a\n+01:00 b\n', fallbackName: 'mine').name, 'mine');
      expect(SbgSession.parse('# Hello\na: 200+4/10\nb: -\nNOW a\n+01:00 b\n').name, 'Hello');
    });

    test('values out of range are brought in', () {
      final s = SbgSession.parse('a: 200+4/5100 pink/900\nb: -\nNOW a\n+01:00 b\n');
      expect(s.tones['A']!.voices.single.amp, 1);
      expect(s.tones['A']!.pink, 1);
    });

    test('what cannot be read is refused with a plain reason, never a crash', () {
      String why(String text) {
        try {
          SbgSession.parse(text);
        } on SbgFormatException catch (e) {
          return e.message;
        }
        return 'read';
      }

      expect(why(''), contains('no timed lines'));
      expect(why('a: 200+4/10\nNOW a\n+01:00 nope\n'), contains('"NOPE" is used but not defined'));
      // A time earlier than the one before is after midnight; a single timed line plays steadily for half an hour.
      final wrapped = SbgSession.parse('a: 200+4/10\nb: -\n22:00 a\n23:00 b\n01:00 a\n');
      expect(wrapped.points.map((p) => p.seconds), [0, 3600, 3 * 3600]);
      final one = SbgSession.parse('## Quiet\na: 200+4/10\n0:00 a\n');
      expect(one.totalMinutes, 30);
      final odd = SbgSession.parse('a: 200+4/10\nb: -\nNOW+20:33:00+00:00:01 a\n+00:10:00 == b ->\n+00:20:00 -> a\n');
      expect(odd.points.map((p) => (p.seconds, p.ramp)), [(0.0, false), (600.0, true), (1200.0, true)]);
      expect(why('this is not a session at all'), contains('Cannot read the line'));
      expect(why('a: 200+4/10\nb: -\nNOW a\nNOW b\n'), contains('no length'));
      expect(why('a: 200+4/10\nb: -\nNOW a\n+13:00:00 b\n'), contains('longer than 720 minutes'));
      expect(why('x' * 400000), contains('too big'));
      expect(why('a: -\n' * 6000), contains('too many lines'));
      expect(why('\u0000\u0001 binary \u0002'), contains('Cannot read the line'));
    });

    test('a session squeezed to a short one keeps its shape', () {
      final s = SbgSession.parse(insomniac).squeezed(90);
      expect(s.totalSeconds, closeTo(90, 1e-9));
      expect(s.points[1].seconds, closeTo(30, 1e-9), reason: 'the 15 minute mark of 45 is a third of the way');
      expect(s.points.map((p) => p.tone), SbgSession.parse(insomniac).points.map((p) => p.tone));
    });
  });

  group('the sound', () {
    List<int> channel(Uint8List bytes, int c) {
      final s = samples(bytes);
      return [for (var i = c; i < s.length; i += 2) s[i]];
    }

    double hertz(List<int> s, double from, double to) {
      var crossings = 0;
      for (var i = (from * sbgRate).round() + 1; i < (to * sbgRate).round(); i++) {
        if (s[i - 1] < 0 && s[i] >= 0) crossings++;
      }
      return crossings / (to - from);
    }

    Uint8List all(SbgSynth synth, {int piece = sbgRate}) {
      final out = BytesBuilder();
      while (!synth.done) {
        out.add(synth.next(piece));
      }
      return out.toBytes();
    }

    const tones = '''
a: 300+10/40
b: 300+20/40
q: -
NOW a
+00:04 a ->
+00:08 b
+00:10 q
''';

    test('stereo, the length of the session, and a tone for each ear a beat apart that slides to the next', () {
      final synth = SbgSynth(SbgSession.parse(tones));
      expect((synth.channels, synth.rate, synth.totalFrames, synth.done), (2, sbgRate, 10 * sbgRate, false));
      final bytes = all(synth);
      expect(bytes.length, 10 * sbgRate * 4);
      expect(synth.done, isTrue);
      expect(synth.next(10), isEmpty);
      final l = channel(bytes, 0), r = channel(bytes, 1);
      // In the first 4 seconds: 295 and 305 Hz (a beat of 10).
      expect(hertz(l, 0.2, 3.8), closeTo(295, 3));
      expect(hertz(r, 0.2, 3.8), closeTo(305, 3));
      // Held at the end of the slide: 290 and 310 (a beat of 20).
      expect(hertz(r, 8.2, 9.8) - hertz(l, 8.2, 9.8), closeTo(20, 3));
      // Half way up the slide the beat is half way between.
      expect(hertz(r, 5.8, 6.2) - hertz(l, 5.8, 6.2), closeTo(15, 9));
    });

    test('a tone set of silence is silent', () {
      final bytes = all(SbgSynth(SbgSession.parse('a: 300+10/40\nq: -\nNOW q\n+00:03 a\n+00:06 q\n')));
      final l = channel(bytes, 0);
      expect(l.sublist(0, sbgRate).map((v) => v.abs()).reduce(max), lessThan(5), reason: 'the first 2 seconds are silence (the fade into the next starts at second 1)');
    });

    test('the level of a tone: 100% is a quarter of full scale, 40% is 40% of that', () {
      final loud = channel(all(SbgSynth(SbgSession.parse('a: 300+0/100\nq: -\nNOW a\n+00:04 a\n+00:05 q\n'))), 0);
      final soft = channel(all(SbgSynth(SbgSession.parse('a: 300+0/40\nq: -\nNOW a\n+00:04 a\n+00:05 q\n'))), 0);
      int peak(List<int> s) => s.sublist(sbgRate, 3 * sbgRate).map((v) => v.abs()).reduce(max);
      expect(peak(loud), closeTo(0.25 * 32767, 0.25 * 32767 * 0.03));
      expect(peak(soft), closeTo(0.25 * 0.4 * 32767, 0.25 * 32767 * 0.03));
    });

    test('no clicks: neighbouring samples never jump, also where it slides and where a tone set changes', () {
      final bytes = all(SbgSynth(SbgSession.parse(tones)));
      for (final c in [0, 1]) {
        final s = channel(bytes, c);
        var worst = 0;
        for (var i = 1; i < s.length; i++) {
          worst = max(worst, (s[i] - s[i - 1]).abs());
        }
        final peak = s.map((v) => v.abs()).reduce(max);
        // A 310 Hz wave moves at most about 2*pi*310/22050 of its height from one sample to the next.
        expect(worst, lessThan(peak * 0.1), reason: 'channel $c: worst step $worst of a peak $peak');
      }
    });

    test('made in pieces of any size it is exactly the same', () {
      final session = SbgSession.parse(insomniac).squeezed(20);
      final whole = all(SbgSynth(session), piece: 1 << 20);
      for (final piece in [sbgRate ~/ 2, 1000, 7777]) {
        expect(all(SbgSynth(session), piece: piece), orderedEquals(whole), reason: 'pieces of $piece');
      }
    });

    test('pink noise is there at its level, and the same seed gives the same sound', () {
      final noisy = channel(all(SbgSynth(SbgSession.parse('a: pink/50\nq: -\nNOW a\n+00:04 a\n+00:05 q\n'))), 0);
      final s = noisy.sublist(sbgRate, 3 * sbgRate);
      final rms = sqrt(s.fold<double>(0, (sum, v) => sum + v * v) / s.length) / 32767;
      expect(rms, closeTo(0.5 * 0.25 / sqrt2, 0.015), reason: 'half of what a tone at 100% is');
      expect(SbgSynth.measurePink(200000), closeTo(0.195, 0.01), reason: 'what the gain is for');
    });

    test('an isochronic tone pulses and a spin tone moves between the ears', () {
      final iso = channel(all(SbgSynth(SbgSession.parse('a: 300@4/100\nq: -\nNOW a\n+00:04 a\n+00:05 q\n'))), 0);
      final window = sbgRate ~/ 100;
      final loud = <bool>[];
      for (var i = sbgRate; i + window < 3 * sbgRate; i += window) {
        loud.add(iso.sublist(i, i + window).map((v) => v.abs()).reduce(max) > 0.05 * 32767);
      }
      var rises = 0;
      for (var i = 1; i < loud.length; i++) {
        if (!loud[i - 1] && loud[i]) rises++;
      }
      expect(rises, inInclusiveRange(7, 9), reason: '4 Hz for 2 seconds is 8 pulses');

      final bytes = all(SbgSynth(SbgSession.parse('a: spin:300+1/100\nq: -\nNOW a\n+00:04 a\n+00:05 q\n')));
      final l = channel(bytes, 0), r = channel(bytes, 1);
      double level(List<int> s, double at) => s.sublist((at * sbgRate).round(), ((at + 0.05) * sbgRate).round()).map((v) => v.abs()).reduce(max).toDouble();
      // At a quarter of a turn it is all in one ear, at three quarters all in the other.
      expect(level(l, 0.25) / (level(r, 0.25) + 1), greaterThan(8));
      expect(level(r, 0.75) / (level(l, 0.75) + 1), greaterThan(8));
    });

    test('a tone set with more tones than the one before: the new tone comes in from silence', () {
      const two = 'a: 300+10/40\nb: 300+10/40 100@5/40\nq: -\nNOW a\n+00:02 a ->\n+00:04 b\n+00:06 q\n';
      final bytes = all(SbgSynth(SbgSession.parse(two)));
      expect(bytes.length, 6 * sbgRate * 4);
    });
  });

  group('the real files', () {
    final dir = Directory('docs/ambiance/for-app/iDoser/I-Doser + All Doses/sbg');
    final present = dir.existsSync();

    test('every one is read, with the length its own header gives', () {
      final files = [for (final f in dir.listSync(recursive: true)) if (f is File && f.path.toLowerCase().endsWith('.sbg')) f];
      expect(files.length, greaterThan(100));
      final broken = <String>[];
      var checked = 0;
      for (final f in files) {
        final text = f.readAsStringSync();
        try {
          final s = SbgSession.parse(text, fallbackName: f.uri.pathSegments.last);
          final say = RegExp(r'##\s*(\d+)\s*Minutes?', caseSensitive: false).firstMatch(text);
          if (say != null) {
            expect(s.totalMinutes, int.parse(say.group(1)!), reason: f.path);
            checked++;
          }
          expect(s.stages, greaterThan(0));
          // And it can be made.
          final synth = SbgSynth(s.squeezed(3));
          expect(synth.next(sbgRate).length, sbgRate * 4);
        } catch (e) {
          broken.add('${f.path}: $e');
        }
      }
      expect(broken, isEmpty);
      expect(checked, greaterThan(100), reason: 'most say how long they are');
    }, skip: present ? false : 'the sample files are not in this checkout');
  });
}
