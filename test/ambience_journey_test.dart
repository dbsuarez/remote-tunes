import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_journey.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_render.dart';
import 'package:remote_tunes/features/ambience/ambience_phone.dart' show PhoneAmbienceFiles;

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'package:remote_tunes/features/ambience/ambience_controller.dart';

Journey journey(String id) => journeys.firstWhere((j) => j.id == id);

void main() {
  group('the journeys that come with the app', () {
    test('four, with the lengths and arcs of the spec', () {
      expect([for (final j in journeys) j.name], ['Build', 'Deep Dive', 'Quick Spark', 'Wind Down']);
      expect([for (final j in journeys) j.totalMinutes], [30, 45, 15, 20]);
      expect([for (final j in journeys) j.arc], ['4 → 10 → 4 Hz', '2 → 8 → 2 Hz', '6 → 12 → 6 Hz', '10 → 4 → 2 Hz']);
      expect([for (final j in journeys) j.ambientName], ['Rain', 'Waves', null, 'Light wind']);
      for (final j in journeys) {
        expect(j.stages.map((s) => s.name), ['Settle', 'Build', 'Peak', 'Release', 'Fade Out']);
        expect(isJourneyId(j.id), isTrue);
        expect(journeyById(j.id), same(j));
      }
      expect(journeyById('rain'), isNull);
    });

    test('the Build journey follows the curve of the spec at each stage boundary', () {
      final j = journey('journey-build');
      double min(double m) => m * 60;
      expect(j.beatAt(0), 4);
      expect(j.volumeAt(0), 0);
      expect(j.volumeAt(min(2)), closeTo(0.2, 1e-9));
      expect(j.beatAt(min(2)), closeTo(4, 1e-9));
      expect(j.beatAt(min(6)), closeTo(7, 1e-9), reason: 'half way up the build');
      expect(j.volumeAt(min(6)), closeTo(0.35, 1e-9));
      expect(j.beatAt(min(10)), closeTo(10, 1e-9));
      expect(j.volumeAt(min(15)), closeTo(0.5, 1e-9));
      expect(j.beatAt(min(20)), closeTo(10, 1e-9));
      expect(j.beatAt(min(22.5)), closeTo(7, 1e-9));
      expect(j.volumeAt(min(25)), closeTo(0.2, 1e-9));
      expect(j.beatAt(min(25)), closeTo(4, 1e-9));
      expect(j.volumeAt(min(30)), closeTo(0, 1e-9));
      expect(j.volumeAt(min(99)), closeTo(0, 1e-9), reason: 'past the end it stays at the end');
      expect(j.volumeAt(-5), 0);
    });

    test('the background layer comes in during the build and goes out in the last stage', () {
      final j = journey('journey-build');
      expect(j.ambientAt(0), 0);
      expect(j.ambientAt(2 * 60), 0);
      expect(j.ambientAt(10 * 60), closeTo(1, 1e-9));
      expect(j.ambientAt(24 * 60), closeTo(1, 1e-9));
      expect(j.ambientAt(30 * 60), closeTo(0, 1e-9));
      expect(journey('journey-quick-spark').ambientAt(10 * 60), 0, reason: 'no background layer');
    });

    test('the beat never jumps between stages (each ends where the next begins) and stays in a gentle range', () {
      for (final j in journeys) {
        for (var i = 0; i < j.stages.length - 1; i++) {
          expect(j.stages[i].beat.$2, j.stages[i + 1].beat.$1, reason: '${j.name} beat after ${j.stages[i].name}');
        }
        for (var t = 0.0; t <= j.totalSeconds; t += 7) {
          expect(j.beatAt(t), inInclusiveRange(1.9, 12.1), reason: '${j.name} at $t');
          expect(j.volumeAt(t), inInclusiveRange(0, 0.5));
        }
      }
    });

    test('the key of a made sound changes with the tone and with anything that is heard', () {
      final j = journey('journey-build');
      expect(j.keyFor(JourneyTone.binaural), j.keyFor(JourneyTone.binaural));
      expect(j.keyFor(JourneyTone.binaural), isNot(j.keyFor(JourneyTone.isochronic)));
      expect(j.keyFor(JourneyTone.binaural), startsWith('build-'));
      final other = Journey(
          id: j.id,
          name: j.name,
          blurb: '',
          stages: [for (final s in j.stages) JourneyStage(name: s.name, minutes: s.minutes + 1, beat: s.beat, volume: s.volume, ambient: s.ambient, purpose: '')]);
      expect(other.keyFor(JourneyTone.binaural), isNot(j.keyFor(JourneyTone.binaural)));
    });

    test('the tone is read back; nonsense is binaural', () {
      expect(JourneyToneX.parse('isochronic'), JourneyTone.isochronic);
      expect(JourneyToneX.parse('x'), JourneyTone.binaural);
      expect(JourneyToneX.parse(null), JourneyTone.binaural);
    });
  });

  group('making the sound', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('journey'));
    tearDown(() => dir.deleteSync(recursive: true));

    // A short one: 2 s at 4 Hz, 4 s rising 4 to 8 Hz, 2 s at 8 Hz; louder than quiet.
    const short = Journey(id: 'journey-test', name: 'Test', blurb: '', stages: [
      JourneyStage(name: 'Settle', minutes: 2 / 60, beat: (4, 4), volume: (0.4, 0.4), ambient: (0, 0), purpose: ''),
      JourneyStage(name: 'Build', minutes: 4 / 60, beat: (4, 8), volume: (0.4, 0.4), ambient: (0, 0), purpose: ''),
      JourneyStage(name: 'Peak', minutes: 2 / 60, beat: (8, 8), volume: (0.4, 0.4), ambient: (0, 0), purpose: ''),
    ]);

    ({int channels, int rate, List<List<int>> samples}) read(String path) {
      final bytes = File(path).readAsBytesSync();
      final d = ByteData.sublistView(bytes);
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      final channels = d.getUint16(22, Endian.little);
      final rate = d.getUint32(24, Endian.little);
      final frames = d.getUint32(40, Endian.little) ~/ (channels * 2);
      final samples = [
        for (var c = 0; c < channels; c++) [for (var i = 0; i < frames; i++) d.getInt16(44 + (i * channels + c) * 2, Endian.little)],
      ];
      return (channels: channels, rate: rate, samples: samples);
    }

    /// Cycles per second in [from, to) seconds, counted from where the sound crosses zero going up.
    double hertzOf(List<int> s, int rate, double from, double to) {
      var crossings = 0;
      for (var i = (from * rate).round() + 1; i < (to * rate).round(); i++) {
        if (s[i - 1] < 0 && s[i] >= 0) crossings++;
      }
      return crossings / (to - from);
    }

    test('binaural: a stereo file of the right size, a tone for each ear a beat apart, and the beat rises', () async {
      final path = '${dir.path}/b.wav';
      final steps = <double>[];
      await renderJourney(short, JourneyTone.binaural, path, onProgress: steps.add);
      expect(File(path).lengthSync(), journeyFileBytes(short, JourneyTone.binaural));
      expect(File('$path.part').existsSync(), isFalse, reason: 'the part file is renamed when whole');
      expect(steps.last, 1);
      expect(steps, orderedEquals([...steps]..sort()));
      final w = read(path);
      expect((w.channels, w.rate), (2, journeyRate));
      expect(w.samples[0], hasLength(8 * journeyRate));
      // First two seconds: ears at 198 and 202 Hz (a beat of 4).
      expect(hertzOf(w.samples[0], w.rate, 0.2, 1.8), closeTo(198, 3));
      expect(hertzOf(w.samples[1], w.rate, 0.2, 1.8), closeTo(202, 3));
      // The last two seconds: 196 and 204 (a beat of 8).
      expect(hertzOf(w.samples[1], w.rate, 6.2, 7.8) - hertzOf(w.samples[0], w.rate, 6.2, 7.8), closeTo(8, 3));
    });

    test('no clicks: neighbouring samples never jump, also where the beat is changing', () async {
      final path = '${dir.path}/c.wav';
      await renderJourney(short, JourneyTone.binaural, path);
      final w = read(path);
      for (final channel in w.samples) {
        var worst = 0;
        for (var i = 1; i < channel.length; i++) {
          worst = max(worst, (channel[i] - channel[i - 1]).abs());
        }
        // A 204 Hz wave at this level moves at most about 2*pi*204/22050 of its height per sample.
        final peak = channel.map((v) => v.abs()).reduce(max);
        expect(worst, lessThan(peak * 0.07), reason: 'worst step $worst of a peak $peak');
      }
    });

    test('the loudness follows the curve: quiet at the start of a fade-in, as set after', () async {
      const fadeIn = Journey(id: 'journey-fade', name: 'F', blurb: '', stages: [
        JourneyStage(name: 'In', minutes: 4 / 60, beat: (6, 6), volume: (0, 0.5), ambient: (0, 0), purpose: ''),
        JourneyStage(name: 'Hold', minutes: 2 / 60, beat: (6, 6), volume: (0.5, 0.5), ambient: (0, 0), purpose: ''),
      ]);
      final path = '${dir.path}/f.wav';
      await renderJourney(fadeIn, JourneyTone.binaural, path);
      final s = read(path).samples[0];
      int peakIn(double from, double to) => s.sublist((from * journeyRate).round(), (to * journeyRate).round()).map((v) => v.abs()).reduce(max);
      expect(peakIn(0, 0.3), lessThan(peakIn(5, 6) * 0.1));
      expect(peakIn(5, 6), closeTo(0.25 * 32767, 0.25 * 32767 * 0.05), reason: 'a volume of 0.5 is made at half of that');
    });

    test('isochronic: a mono file whose sound switches on and off at the pulse rate', () async {
      final path = '${dir.path}/i.wav';
      await renderJourney(short, JourneyTone.isochronic, path);
      expect(File(path).lengthSync(), journeyFileBytes(short, JourneyTone.isochronic));
      final w = read(path);
      expect(w.channels, 1);
      // In the first two seconds the pulse is 4 Hz: count how many times the loudness rises past half.
      final s = w.samples[0];
      final window = journeyRate ~/ 100; // 10 ms
      final loud = <bool>[];
      for (var i = 0; i + window < 2 * journeyRate; i += window) {
        var peak = 0;
        for (var k = i; k < i + window; k++) {
          peak = max(peak, s[k].abs());
        }
        loud.add(peak > 0.1 * 32767 * 0.5);
      }
      var rises = 0;
      for (var i = 1; i < loud.length; i++) {
        if (!loud[i - 1] && loud[i]) rises++;
      }
      expect(rises, inInclusiveRange(7, 9), reason: '4 Hz for 2 seconds is 8 pulses');
    });

    test('a file that is there is used and not made again', () async {
      final path = '${dir.path}/k.wav';
      File(path).writeAsBytesSync([1, 2, 3]);
      await renderJourney(short, JourneyTone.binaural, path);
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
    });

    test('a journey of the real size has the file size the cache expects', () {
      expect(journeyFileBytes(journeys[0], JourneyTone.binaural), 44 + 30 * 60 * journeyRate * 4);
      expect(journeyFileBytes(journeys[0], JourneyTone.isochronic), 44 + 30 * 60 * journeyRate * 2);
      final all = journeys.fold<int>(0, (sum, j) => sum + journeyFileBytes(j, JourneyTone.binaural));
      expect(all, lessThan(800 * 1024 * 1024), reason: 'all four fit the cap together');
    });
  });

  group('the made journeys on the phone', () {
    late Directory dir;
    late PhoneAmbienceFiles files;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('madej');
      files = PhoneAmbienceFiles(() async => dir);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a file name is read back to its journey and tone', () {
      final j = journey('journey-wind-down');
      final back = madeJourneyOf('${j.keyFor(JourneyTone.isochronic)}.wav')!;
      expect((back.journey.id, back.tone), ('journey-wind-down', JourneyTone.isochronic));
      expect(madeJourneyOf('wind-down-00000000.wav'), isNull, reason: 'a hash this version would not make');
      expect(madeJourneyOf('nonsense.wav'), isNull);
    });

    test('the list says what each is and how big, newest first; delete takes away only what is named', () async {
      final folder = Directory('${dir.path}/journeys')..createSync();
      final a = '${journey('journey-build').keyFor(JourneyTone.binaural)}.wav';
      final b = '${journey('journey-quick-spark').keyFor(JourneyTone.isochronic)}.wav';
      File('${folder.path}/$a').writeAsBytesSync(List.filled(2048, 1));
      File('${folder.path}/$b').writeAsBytesSync(List.filled(1024, 1));
      File('${folder.path}/old-12345678.wav').writeAsBytesSync([1]);
      File('${folder.path}/$a').setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      File('${folder.path}/$b.part').writeAsBytesSync([1]); // being made: not listed
      File('${dir.path}/keep.wav').writeAsBytesSync([1]);
      final list = await files.list();
      expect(list.map((m) => m.name), unorderedEquals(['Build', 'Quick Spark', 'Made by an older version']));
      expect(list.first.used.isAfter(list.last.used) || list.first.used == list.last.used, isTrue, reason: 'newest first');
      expect(list.firstWhere((m) => m.file == a).bytes, 2048);
      expect(list.firstWhere((m) => m.file == a).tone, JourneyTone.binaural);
      expect(list.firstWhere((m) => m.name.startsWith('Made by')).tone, isNull);
      await files.delete([a, '../keep.wav', 'old-12345678.wav', 'notes.txt']);
      expect((await files.list()).map((m) => m.file), [b]);
      expect(File('${dir.path}/keep.wav').existsSync(), isTrue, reason: 'only the journeys folder is touched');
    });
  });

  group('in Ambience', () {
    late FakeEngine engine;
    late FakeFiles files;
    late AmbienceController c;
    setUp(() {
      engine = FakeEngine();
      files = FakeFiles();
      c = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore());
    });
    tearDown(() async {
      await c.stop();
      c.dispose();
    });

    test('a journey is made first, with its progress shown, and then plays once', () async {
      await c.load();
      final gate = files.prepareGate = Completer<void>();
      final seen = <double>[];
      c.addListener(() => seen.addAll(c.state.preparing.values));
      final on = c.setActive('journey-build', true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(c.state.preparing.keys, ['journey-build']);
      expect(engine.voices, isEmpty, reason: 'nothing plays while it is being made');
      gate.complete();
      await on;
      expect(files.prepared, ['journey-build|journey:binaural']);
      expect(seen, contains(0.5));
      expect(c.state.preparing, isEmpty);
      expect(engine.voices.keys, contains('journey-build'));
      expect(engine.onceOnly, contains('journey-build'), reason: 'it plays once, not in a loop');
      expect(c.state.playing, isTrue);
    });

    test('the tone chosen is what is made, and is kept', () async {
      await c.setJourneyTone(JourneyTone.isochronic);
      await c.setActive('journey-quick-spark', true);
      expect(files.prepared.single, 'journey-quick-spark|journey:isochronic');
      expect(c.state.journeyTone, JourneyTone.isochronic);
      final json = c.state.toJson();
      expect(AmbienceStateTone.read(json), JourneyTone.isochronic);
    });

    test('when it cannot be made, it says so and nothing plays', () async {
      files.prepareFails = true;
      await expectLater(c.setActive('journey-build', true), throwsA(anything));
      expect(engine.voices, isEmpty);
      expect(c.state.preparing, isEmpty);
      expect(c.state.active, isEmpty);
    });

    test('its rain comes in by itself under it, and goes with it', () async {
      await c.addFile('rain', '/down/rain.mp3');
      await c.setActive('journey-build', true);
      expect(c.state.active.keys, containsAll(['journey-build', 'rain']));
      // At the start the journey has none of its background layer yet.
      engine.remaining = const Duration(minutes: 30);
      await c.setMaster(1);
      expect(engine.voices['rain'], 0, reason: 'the layer is silent at the start');
      // Half way through the peak it is fully there (as loud as it is set).
      engine.remaining = const Duration(minutes: 15);
      await c.setMaster(1);
      expect(engine.voices['rain'], greaterThan(0.3));
      await c.setActive('journey-build', false);
      expect(c.state.active.keys, isNot(contains('rain')));
      expect(engine.voices.keys, isNot(contains('rain')));
    });

    test('the rain that was already on is left alone', () async {
      await c.addFile('rain', '/down/rain.mp3');
      await c.setActive('rain', true);
      await c.setActive('journey-build', true);
      await c.setActive('journey-build', false);
      expect(c.state.active.keys, contains('rain'));
    });

    test('a journey without a file for its background layer plays on its own', () async {
      await c.setActive('journey-deep-dive', true);
      expect(c.state.active.keys, ['journey-deep-dive']);
    });

    test('when it has played to its end it switches off, with its layer', () async {
      await c.addFile('rain', '/down/rain.mp3');
      await c.setActive('journey-build', true);
      engine.ended?.call('journey-build');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.active, isEmpty);
      expect(c.state.playing, isFalse);
    });
  });
}

class AmbienceStateTone {
  static JourneyTone read(Map<String, dynamic> json) => JourneyToneX.parse(json['jtone']);
}
