import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_journey.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_builder.dart';
import 'package:remote_tunes/features/ambience/ambience_icons.dart' show ambienceDefaultPictures;
import 'package:remote_tunes/features/ambience/ambience_journey_goals.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_render.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_synth.dart';
import 'package:remote_tunes/features/ambience/ambience_phone.dart' show PhoneAmbienceFiles;

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'package:remote_tunes/features/ambience/ambience_controller.dart';

Journey journey(String id) => journeys.firstWhere((j) => j.id == id);

/// A player with a song, that says what it was asked (as the real one tells ambience in its own time).
class _Song implements AmbienceMusicLink {
  String title = 'Song';
  bool playing = false;
  double volume = 0.8;
  final volumes = <double>[];
  AmbienceController? ambience;

  @override
  AmbienceMusic get now => AmbienceMusic(title: title, playing: playing, volume: volume);

  @override
  Future<void> play() async {
    playing = true;
    unawaited(ambience?.musicStarted());
  }

  @override
  Future<void> pause() async {
    if (!playing) return;
    playing = false;
    unawaited(ambience?.musicStopped());
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    volumes.add(v);
  }
}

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

    test('the steady tone is part of the key, only for Solfeggio', () {
      final j = journey('journey-build');
      expect(j.keyFor(JourneyTone.solfeggio, hz: 528), isNot(j.keyFor(JourneyTone.solfeggio, hz: 396)));
      expect(j.keyFor(JourneyTone.binaural, hz: 528), j.keyFor(JourneyTone.binaural, hz: 396), reason: 'binaural does not use it');
      expect(j.keyFor(JourneyTone.binaural), startsWith('build-'));
      expect(madeJourneyOf('${j.keyFor(JourneyTone.solfeggio, hz: 417)}.wav')!.hz, 417);
      expect(madeJourneyOf('${j.keyFor(JourneyTone.isochronic)}.wav')!.hz, isNull);
    });

    test('what is asked of the files is written and read back; a steady tone outside the choices is the usual one', () {
      final own = newJourney('journey-own-3');
      final text = journeyRequest(JourneyTone.solfeggio, 639, own);
      final back = parseJourneyRequest(text)!;
      expect((back.tone, back.hz), (JourneyTone.solfeggio, 639));
      expect(Journey.decode(back.definition!)!.id, 'journey-own-3');
      expect(parseJourneyRequest(journeyRequest(JourneyTone.binaural, 200))!.definition, isNull);
      expect(parseJourneyRequest('journey:binaural:12345')!.hz, journeyDefaultHz);
      expect(parseJourneyRequest('rain.mp3'), isNull);
      expect(parseJourneyRequest(null), isNull);
      expect(journeyHzOr(528), 528);
      expect(journeyHzOr('x'), journeyDefaultHz);
    });

    test('the tone is read back; nonsense is binaural', () {
      expect(JourneyToneX.parse('isochronic'), JourneyTone.isochronic);
      expect(JourneyToneX.parse('x'), JourneyTone.binaural);
      expect(JourneyToneX.parse(null), JourneyTone.binaural);
    });
  });

  group('starting from a feeling', () {
    test('there are eleven, with plain names, each with its own beat shape', () {
      expect(journeyGoals.map((g) => g.name), ['Sleep', 'Deep rest', 'Calm', 'Relax', 'Meditate', 'Warm', 'Creative', 'Uplift', 'Focus', 'Bright', 'Energise']);
      expect({for (final g in journeyGoals) g.id}, hasLength(journeyGoals.length));
      expect({for (final g in journeyGoals) g.arc}, hasLength(journeyGoals.length), reason: 'no two the same');
      for (final g in journeyGoals) {
        expect(g.blurb, isNotEmpty);
        expect(g.blurb.toLowerCase(), isNot(contains('cure')), reason: g.name);
        expect(g.blurb.toLowerCase(), isNot(contains('heal')), reason: g.name);
      }
      expect(journeyGoals.first.arc, '6 → 1.5 Hz');
      expect(journeyGoals.last.arc, '10 → 18 → 11 Hz');
    });

    test('each makes a journey that can be made: five stages, the length asked, in range, nothing jumping', () {
      for (final g in journeyGoals) {
        for (final minutes in [5.0, 30.0, 60.0]) {
          final j = journeyForGoal('journey-own-1', g, minutes: minutes, underneathId: 'rain', underneathName: 'Rain');
          expect(Journey.fromJson(j.toJson()), isNotNull, reason: '${g.name} $minutes');
          expect(j.stages, hasLength(5));
          expect(j.totalSeconds / 60, closeTo(minutes, 1e-9));
          for (var i = 0; i < 4; i++) {
            expect(j.stages[i].beat.$2, j.stages[i + 1].beat.$1, reason: '${g.name} beat after ${j.stages[i].name}');
            expect(j.stages[i].volume.$2, j.stages[i + 1].volume.$1, reason: '${g.name} volume');
            expect(j.stages[i].ambient.$2, j.stages[i + 1].ambient.$1, reason: '${g.name} underneath');
          }
          for (final s in j.stages) {
            expect(s.beat.$1, inInclusiveRange(journeyLowestBeat, journeyHighestBeat));
            expect(s.beat.$2, inInclusiveRange(journeyLowestBeat, journeyHighestBeat));
            expect(s.volume.$1, inInclusiveRange(0, journeyLoudest));
            expect(s.volume.$2, inInclusiveRange(0, journeyLoudest));
          }
          expect(j.volumeAt(0), 0);
          expect(j.volumeAt(j.totalSeconds), closeTo(0, 1e-9), reason: 'it ends quietly');
          expect(j.beatAt(j.totalSeconds * 0.5), closeTo(g.target, 1e-9), reason: 'it holds the target in the middle');
        }
      }
    });

    test('the sound underneath is only there when one is given', () {
      final g = journeyGoals.firstWhere((g) => g.id == 'focus');
      final with_ = journeyForGoal('journey-own-1', g, minutes: 20, underneathId: 'wind', underneathName: 'Light wind');
      expect((with_.ambientSoundId, with_.ambientName), ('wind', 'Light wind'));
      expect(with_.ambientAt(10 * 60), closeTo(1, 1e-9));
      final without = journeyForGoal('journey-own-1', g, minutes: 20);
      expect(without.ambientSoundId, isNull);
      expect(without.ambientAt(10 * 60), 0);
      expect(journeyForGoal('journey-own-1', g, minutes: 20, name: 'Mine').name, 'Mine');
    });

    test('a beat is described in plain words, with no claim', () {
      expect(beatWord(1), 'very slow, deepest rest');
      expect(beatWord(3), 'slow, deep rest');
      expect(beatWord(6), 'dreamy, meditative');
      expect(beatWord(10), 'calm and relaxed');
      expect(beatWord(13), 'awake, relaxed focus');
      expect(beatWord(18), 'lively, alert');
    });
  });

  group('the ready-made journeys of the feelings', () {
    test('one for each of the eleven feelings, in its own length, with its sound underneath', () {
      expect(feelingJourneys, hasLength(journeyGoals.length));
      expect(feelingJourneys.map((j) => j.name), journeyGoals.map((g) => g.name));
      for (final (i, j) in feelingJourneys.indexed) {
        final g = journeyGoals[i];
        expect(j.id, 'journey-feel-${g.id}');
        expect(j.totalMinutes, g.minutes.round(), reason: j.name);
        expect(j.ambientSoundId, g.underneath, reason: j.name);
        expect(j.own, isFalse, reason: 'they come with the app: not edited or deleted');
        expect(journeyById(j.id), same(j));
        expect(j.arc, g.arc);
        expect(j.stages, hasLength(5));
      }
      expect({for (final j in feelingJourneys) j.id}, hasLength(11));
      expect({for (final j in [...journeys, ...feelingJourneys]) j.keyFor(JourneyTone.binaural)}, hasLength(15), reason: 'no two make the same file');
      expect(feelingJourneys.first.totalMinutes, 45, reason: 'Sleep is long');
      expect(feelingJourneys.last.totalMinutes, 15, reason: 'Energise is short');
    });

    test('each is a sound of Ambience that plays once, with a picture of its own', () {
      for (final j in feelingJourneys) {
        final s = ambienceCatalog.where((s) => s.id == j.id).single;
        expect((s.name, s.category, s.once, s.available), (j.name, ambienceJourneyCategory, true, true));
        expect(ambienceDefaultPictures[j.id], startsWith('game:'), reason: j.name);
      }
      expect({for (final j in feelingJourneys) ambienceDefaultPictures[j.id]}, hasLength(11), reason: 'no two the same picture');
      expect({for (final j in [...journeys, ...feelingJourneys]) ambienceDefaultPictures[j.id]}, hasLength(15));
    });

    test('a made file is read back to its feeling', () {
      final j = feelingJourneys.firstWhere((j) => j.id == 'journey-feel-focus');
      final back = madeJourneyOf('${j.keyFor(JourneyTone.isochronic)}.wav')!;
      expect((back.journey.name, back.tone), ('Focus', JourneyTone.isochronic));
    });
  });

  group('a journey of your own', () {
    Journey mine() => newJourney('journey-own-1');

    test('starts as a copy of Build, in the shares of its stages, and the minutes are what was asked', () {
      final j = mine();
      expect(j.own, isTrue);
      expect(j.totalMinutes, 30);
      expect([for (final s in j.stages) s.minutes], [2, 8, 10, 5, 5]);
      expect(newJourney('journey-own-2', minutes: 15).totalMinutes, 15);
      expect(journey('journey-build').own, isFalse);
    });

    test('a different length keeps the shares of the stages', () {
      final j = withMinutes(mine(), 60);
      expect(j.totalMinutes, 60);
      expect([for (final s in j.stages) s.minutes], [4, 16, 20, 10, 10]);
      expect(j.stages[1].beat, mine().stages[1].beat, reason: 'what is heard is the same, only slower');
    });

    test('a stage that is changed pulls its neighbours to meet it: where one ends the next begins', () {
      final j = mine();
      final changed = withStage(
          j, 2, JourneyStage(name: 'Peak', minutes: 10, beat: (12, 14), volume: (0.4, 0.45), ambient: (0.5, 0.6), purpose: ''));
      expect(changed.stages[1].beat.$2, 12, reason: 'the stage before ends where this starts');
      expect(changed.stages[1].volume.$2, 0.4);
      expect(changed.stages[1].ambient.$2, 0.5);
      expect(changed.stages[3].beat.$1, 14, reason: 'the stage after starts where this ends');
      expect(changed.stages[3].volume.$1, 0.45);
      for (var i = 0; i < 4; i++) {
        expect(changed.stages[i].beat.$2, changed.stages[i + 1].beat.$1);
        expect(changed.stages[i].volume.$2, changed.stages[i + 1].volume.$1);
      }
      expect(withStage(j, 0, j.stages[0]).stages.length, 5);
      expect(withStage(j, 4, j.stages[4]).stages.length, 5);
    });

    test('is written and read back; the key follows what is heard', () {
      final j = withMinutes(mine(), 20);
      final back = Journey.fromJson(j.toJson())!;
      expect(back.toJson(), j.toJson());
      expect(back.keyFor(JourneyTone.binaural), j.keyFor(JourneyTone.binaural));
      expect(Journey.decode(j.encoded)!.toJson(), j.toJson());
      expect(withMinutes(j, 25).keyFor(JourneyTone.binaural), isNot(j.keyFor(JourneyTone.binaural)));
    });

    test('what cannot be made is refused, and what is out of range is brought in', () {
      final good = mine().toJson();
      expect(Journey.fromJson(null), isNull);
      expect(Journey.fromJson({...good, 'id': 'journey-build'}), isNull, reason: 'not a name of a journey of the owner');
      expect(Journey.fromJson({...good, 'stages': (good['stages'] as List).take(4).toList()}), isNull, reason: 'five stages');
      expect(Journey.fromJson(withMinutes(mine(), 61 * 1).toJson()), isNull, reason: 'at most an hour');
      expect(Journey.decode('not base64 !!'), isNull);
      final wild = Map<String, dynamic>.from(good);
      wild['stages'] = [
        for (final s in good['stages'] as List) {...(s as Map<String, dynamic>), 'beat': [-5, 999], 'vol': [0, 7], 'amb': [-1, 3]},
      ];
      final tamed = Journey.fromJson(wild)!;
      expect(tamed.stages.first.beat, (journeyLowestBeat, journeyHighestBeat));
      expect(tamed.stages.first.volume, (0, journeyLoudest));
      expect(tamed.stages.first.ambient, (0, 1));
      expect(Journey.fromJson({...good, 'name': '   '})!.name, 'My journey');
      expect(Journey.fromJson({...good, 'name': 'x' * 99})!.name.length, journeyNameLength);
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

    test('made a piece at a time, in any size of pieces, it is exactly what is written to the file', () async {
      final path = '${dir.path}/p.wav';
      await renderJourney(short, JourneyTone.binaural, path);
      final file = File(path).readAsBytesSync().sublist(44);
      for (final piece in [journeyRate ~/ 2, 1000, 7777]) {
        final synth = JourneySynth(short, JourneyTone.binaural);
        final out = BytesBuilder();
        while (!synth.done) {
          out.add(synth.next(piece));
        }
        expect(out.length, file.length, reason: 'pieces of $piece');
        expect(out.toBytes(), orderedEquals(file), reason: 'pieces of $piece: no break where they meet');
      }
      final synth = JourneySynth(short, JourneyTone.binaural);
      expect((synth.channels, synth.rate, synth.totalFrames, synth.done), (2, journeyRate, 8 * journeyRate, false));
      synth.next(synth.totalFrames + 5);
      expect(synth.done, isTrue);
      expect(synth.next(10), isEmpty, reason: 'nothing after the end');
      expect(JourneySynth(short, JourneyTone.isochronic).channels, 1);
    });

    test('a file that is there is used and not made again', () async {
      final path = '${dir.path}/k.wav';
      File(path).writeAsBytesSync([1, 2, 3]);
      await renderJourney(short, JourneyTone.binaural, path);
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
    });

    test('solfeggio: a steady tone in mono, only the loudness changes', () async {
      final path = '${dir.path}/s.wav';
      await renderJourney(short, JourneyTone.solfeggio, path, hz: 396);
      expect(File(path).lengthSync(), journeyFileBytes(short, JourneyTone.solfeggio));
      final w = read(path);
      expect(w.channels, 1);
      // The same pitch at the start (beat 4) and the end (beat 8): the beat is not used.
      expect(hertzOf(w.samples[0], w.rate, 0.2, 1.8), closeTo(396, 3));
      expect(hertzOf(w.samples[0], w.rate, 6.2, 7.8), closeTo(396, 3));
      final s = w.samples[0];
      expect(s.sublist(0, journeyRate).map((v) => v.abs()).reduce(max), greaterThan(0.15 * 32767), reason: 'a volume of 0.4 is made at 0.2');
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

  group('the song in the player under a journey', () {
    late FakeEngine engine;
    late _Song song;
    late AmbienceController c;

    Journey withMusic() => newJourney('journey-own-6').copyWithAmbient(journeyMusicId, 'Music');

    setUp(() {
      engine = FakeEngine();
      song = _Song();
      c = AmbienceController(engine: engine, files: FakeFiles(), store: MemoryAmbienceStore(), music: song);
      song.ambience = c;
    });
    tearDown(() async {
      await c.stop();
      c.dispose();
    });

    test('it starts silent, follows the journey\'s curve (at most 60% of the player\'s volume), and stops with it, the volume put back', () async {
      await c.load();
      await c.saveJourney(withMusic());
      await c.setActive('journey-own-6', true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(song.playing, isTrue, reason: 'it was not playing: the journey starts it');
      expect(song.volumes.first, 0, reason: 'it comes in from silence');
      // In the peak (15 minutes of 30 left) the song is at its share of the player's volume.
      engine.remaining = const Duration(minutes: 15);
      await c.setMaster(1);
      expect(song.volume, closeTo(0.8 * AmbienceController.journeyMusicShare, 1e-9));
      // Early on it is still quiet.
      engine.remaining = const Duration(minutes: 29);
      await c.setMaster(1);
      expect(song.volume, lessThan(0.01));
      await c.setActive('journey-own-6', false);
      expect(song.playing, isFalse);
      expect(song.volume, 0.8, reason: 'the player\'s own volume is back');
    });

    test('music that was playing already comes in from silence too, and stops at the end with its volume back', () async {
      song.playing = true;
      await c.load();
      await c.saveJourney(withMusic());
      await c.setActive('journey-own-6', true);
      expect(song.volumes.first, 0);
      engine.ended?.call('journey-own-6');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(song.playing, isFalse);
      expect(song.volume, 0.8);
    });

    test('with no song in the player the journey plays on its own and the player is left alone', () async {
      song.title = '';
      await c.load();
      await c.saveJourney(withMusic());
      await c.setActive('journey-own-6', true);
      expect(engine.voices.keys, ['journey-own-6']);
      expect(song.volumes, isEmpty);
      expect(song.playing, isFalse);
    });

    test('Stop puts the volume back too', () async {
      await c.load();
      await c.saveJourney(withMusic());
      await c.setActive('journey-own-6', true);
      await c.stop();
      expect(song.volume, 0.8);
      expect(song.playing, isFalse);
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

    test('played live: made as it plays, nothing prepared or kept, with the tone and the steady tone chosen', () async {
      await c.load();
      await c.setJourneyTone(JourneyTone.solfeggio);
      await c.setJourneyFrequency(417);
      await c.setJourneyLive(true);
      expect(c.state.journeyLive, isTrue);
      await c.setActive('journey-quick-spark', true);
      expect(files.prepared, isEmpty, reason: 'no file is made');
      final synth = engine.streams['journey-quick-spark']! as JourneySynth;
      expect((synth.journey.id, synth.tone, synth.hz), ('journey-quick-spark', JourneyTone.solfeggio, 417));
      expect(engine.onceOnly, contains('journey-quick-spark'));
      expect(c.state.playing, isTrue);
      expect(c.state.preparing, isEmpty);
      final sent = AmbienceState.fromJson(c.state.toJson());
      expect(sent.journeyLive, isTrue);
      await c.setActive('journey-quick-spark', false);
      expect(engine.voices, isEmpty);
      await c.setJourneyLive(false);
      await c.setActive('journey-quick-spark', true);
      expect(files.prepared, isNotEmpty, reason: 'back to a file');
    });

    test('live, one of your own is made from its definition too, and its sound underneath comes in', () async {
      await c.addFile('rain', '/down/rain.mp3');
      await c.load();
      await c.setJourneyLive(true);
      await c.saveJourney(withMinutes(newJourney('journey-own-8').copyWithAmbient('rain', 'Rain'), 10));
      await c.setActive('journey-own-8', true);
      expect((engine.streams['journey-own-8']! as JourneySynth).journey.totalMinutes, 10);
      expect(c.state.active.keys, containsAll(['journey-own-8', 'rain']));
    });

    test('a journey that cannot be played live says so, and nothing plays', () async {
      await c.load();
      await c.setJourneyLive(true);
      engine.broken.add('journey-build');
      await c.setActive('journey-build', true);
      expect(c.state.error, contains("couldn't be played"));
      expect(engine.voices, isEmpty);
    });

    test('a preview plays the squeezed journey live, is not kept, and makes way for and is replaced by others', () async {
      await c.load();
      await c.addFile('rain', '/down/rain.mp3');
      final squeezed = withMinutes(newJourney('journey-own-1').copyWithAmbient('rain', 'Rain'), journeyPreviewMinutes);
      await c.previewJourney(squeezed);
      final synth = engine.streams[journeyPreviewId]! as JourneySynth;
      expect(synth.journey.totalSeconds, closeTo(90, 1e-6));
      expect(synth.journey.id, journeyPreviewId);
      expect(files.prepared, isEmpty, reason: 'it is made as it plays, nothing is kept');
      expect(c.state.sounds.where((s) => s.id == journeyPreviewId).single.name, 'Preview');
      expect(c.state.active.keys, containsAll([journeyPreviewId, 'rain']), reason: 'its sound underneath comes in');
      // Another journey makes way for it, and it for another.
      await c.setActive('journey-quick-spark', true);
      await c.previewJourney(squeezed);
      expect(c.state.active.keys, isNot(contains('journey-quick-spark')));
      await c.stopPreview();
      expect(c.state.active, isEmpty);
      expect(c.state.sounds.any((s) => s.id == journeyPreviewId), isFalse, reason: 'it is gone');
      expect(engine.voices, isEmpty);
      await c.stopPreview(); // nothing to stop: fine
    });

    test('Stop ends a preview and it is not in the list afterwards; one that cannot be made is refused', () async {
      await c.load();
      await c.previewJourney(withMinutes(newJourney('journey-own-1'), 1.5));
      expect(c.state.playing, isTrue);
      await c.stop();
      expect(c.state.active, isEmpty);
      expect(c.state.sounds.any((s) => s.id == journeyPreviewId), isFalse);
      final broken = newJourney('journey-own-1');
      await expectLater(
          c.previewJourney(Journey(id: broken.id, name: 'x', blurb: '', stages: broken.stages.take(3).toList())), throwsA(isA<AmbienceException>()));
    });

    test('the sound under a journey that comes with the app can be changed, and restored', () async {
      await c.load();
      await c.addFile('rain', '/down/rain.mp3');
      await c.addFile('ocean', '/down/ocean.mp3');
      // Quick Spark has nothing under it; Build has rain.
      await c.setJourneyUnderneath('journey-quick-spark', 'ocean');
      expect(c.state.journeyUnder, {'journey-quick-spark': 'ocean'});
      await c.setActive('journey-quick-spark', true);
      expect(c.state.active.keys, containsAll(['journey-quick-spark', 'ocean']), reason: 'the new sound comes in');
      engine.remaining = const Duration(minutes: 7);
      await c.setMaster(1);
      expect(engine.voices['ocean'], greaterThan(0.1), reason: 'with the usual shape: in during the peak');
      await c.setActive('journey-quick-spark', false);
      expect(c.state.active.keys, isNot(contains('ocean')));
      // Nothing under Build, although its rain is there.
      await c.setJourneyUnderneath('journey-build', null);
      await c.setActive('journey-build', true);
      expect(c.state.active.keys, isNot(contains('rain')));
      await c.setActive('journey-build', false);
      // Back to the usual.
      await c.resetJourneyUnderneath('journey-build');
      await c.resetJourneyUnderneath('journey-quick-spark');
      expect(c.state.journeyUnder, isEmpty);
      await c.setActive('journey-build', true);
      expect(c.state.active.keys, contains('rain'));
      await c.setActive('journey-quick-spark', true);
      expect(c.state.active.keys, isNot(contains('ocean')));
    });

    test('the choice is kept, travels to the other phone, and only a journey that comes with the app has one', () async {
      final store = MemoryAmbienceStore();
      final a = AmbienceController(engine: engine, files: files, store: store);
      await a.load();
      await a.setJourneyUnderneath('journey-wind-down', journeyMusicId);
      await a.setJourneyUnderneath('journey-feel-focus', null);
      await a.stop();
      final b = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: store);
      await b.load();
      expect(b.state.journeyUnder, {'journey-wind-down': journeyMusicId, 'journey-feel-focus': ''});
      expect(AmbienceState.fromJson(b.state.toJson()).journeyUnder, b.state.journeyUnder);
      await expectLater(b.setJourneyUnderneath('journey-own-1', 'rain'), throwsA(isA<AmbienceException>()));
      await expectLater(b.setJourneyUnderneath('rain', 'ocean'), throwsA(isA<AmbienceException>()));
      a.dispose();
      b.dispose();
    });

    test('a journey of your own is kept, listed, made from its definition, and deleted', () async {
      await c.load();
      final j = newJourney('journey-own-77');
      await c.saveJourney(withMinutes(j, 10));
      expect(c.state.ownJourneys.single.name, 'My journey');
      expect(c.state.sounds.where((s) => s.id == 'journey-own-77').single.once, isTrue);
      expect(c.state.sounds.where((s) => s.id == 'journey-own-77').single.available, isTrue);
      expect(c.state.sounds.where((s) => s.id == 'journey-own-77').single.category, ambienceJourneyCategory);
      await c.setActive('journey-own-77', true);
      final asked = files.prepared.single;
      expect(asked, startsWith('journey-own-77|journey:binaural:'));
      expect(Journey.decode(asked.split(':').last)!.totalMinutes, 10, reason: 'the files get its definition to make it from');
      expect(engine.voices.keys, contains('journey-own-77'));
      // Another run of the app reads it back.
      await c.deleteJourney('journey-own-77');
      expect(c.state.ownJourneys, isEmpty);
      expect(engine.voices, isEmpty);
      expect(c.state.active, isEmpty);
    });

    test('is kept between runs, and travels to the other phone', () async {
      final store = MemoryAmbienceStore();
      final a = AmbienceController(engine: engine, files: files, store: store);
      await a.load();
      await a.saveJourney(newJourney('journey-own-5', minutes: 20));
      await a.stop();
      final b = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: store);
      await b.load();
      expect(b.state.ownJourneys.single.id, 'journey-own-5');
      final sent = AmbienceState.fromJson(b.state.toJson());
      expect(sent.ownJourneys.single.totalMinutes, 20);
      a.dispose();
      b.dispose();
    });

    test('changing one that is playing stops it; at most twelve; only the owner\'s kind can be saved', () async {
      await c.load();
      await c.saveJourney(newJourney('journey-own-1'));
      await c.setActive('journey-own-1', true);
      expect(c.state.playing, isTrue);
      await c.saveJourney(withMinutes(newJourney('journey-own-1'), 15));
      expect(c.state.active, isEmpty, reason: 'it was changed');
      expect(c.state.ownJourneys.single.totalMinutes, 15);
      for (var i = 2; i <= 12; i++) {
        await c.saveJourney(newJourney('journey-own-$i'));
      }
      expect(c.state.ownJourneys, hasLength(12));
      await expectLater(c.saveJourney(newJourney('journey-own-13')), throwsA(isA<AmbienceException>()));
      await expectLater(c.saveJourney(journey('journey-build')), throwsA(isA<AmbienceException>()));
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
      expect(files.prepared, ['journey-build|journey:binaural:528']);
      expect(seen, contains(0.5));
      expect(c.state.preparing, isEmpty);
      expect(engine.voices.keys, contains('journey-build'));
      expect(engine.onceOnly, contains('journey-build'), reason: 'it plays once, not in a loop');
      expect(c.state.playing, isTrue);
    });

    test('the steady tone of a Solfeggio journey is chosen, kept and sent', () async {
      await c.setJourneyTone(JourneyTone.solfeggio);
      await c.setJourneyFrequency(741);
      await c.setJourneyFrequency(12345);
      expect(c.state.journeyHz, 741, reason: 'one that is not offered is ignored');
      await c.setActive('journey-quick-spark', true);
      expect(files.prepared.single, 'journey-quick-spark|journey:solfeggio:741');
      final sent = AmbienceState.fromJson(c.state.toJson());
      expect((sent.journeyTone, sent.journeyHz), (JourneyTone.solfeggio, 741));
    });

    test('the tone chosen is what is made, and is kept', () async {
      await c.setJourneyTone(JourneyTone.isochronic);
      await c.setActive('journey-quick-spark', true);
      expect(files.prepared.single, 'journey-quick-spark|journey:isochronic:528');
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
