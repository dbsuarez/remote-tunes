import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_import.dart';
import 'package:remote_tunes/features/ambience/ambience_tone_editor.dart';
import 'package:remote_tunes/features/ambience/ambience_tones.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

/// The samples of one channel.
List<int> samples(Uint8List wav, [int channel = 0]) {
  final d = ByteData.sublistView(wav);
  final channels = d.getUint16(22, Endian.little);
  final frames = (d.lengthInBytes - 44) ~/ (2 * channels);
  return [for (var i = 0; i < frames; i++) d.getInt16(44 + (i * channels + channel) * 2, Endian.little)];
}

/// How often the wave crosses zero going up, per second.
double heard(List<int> s) {
  var crossings = 0;
  var before = s.last;
  for (final v in s) {
    if (before < 0 && v >= 0) crossings++;
    before = v;
  }
  return crossings / (s.length / 44100);
}

/// The biggest step between neighbours, the end running into the start included.
int jump(List<int> s) {
  var most = (s.first - s.last).abs();
  for (var i = 1; i < s.length; i++) {
    most = max(most, (s[i] - s[i - 1]).abs());
  }
  return most;
}

void main() {
  late FakeEngine engine;
  late FakeFiles files;
  late MemoryAmbienceStore store;
  late AmbienceController c;

  AmbienceController make() => AmbienceController(engine: engine, files: files, store: store);

  setUp(() {
    engine = FakeEngine();
    files = FakeFiles();
    store = MemoryAmbienceStore();
    c = make();
  });

  group('the sound of a tone', () {
    test('every built-in one has its frequency and loops without a click', () {
      for (final e in solfeggioTones.entries) {
        final wav = toneWav(builtInTone(e.key)!);
        final s = samples(wav);
        expect(ByteData.sublistView(wav).getUint16(22, Endian.little), 1, reason: 'mono');
        expect(s, hasLength(44100 * 4));
        expect(heard(s), closeTo(e.value, 0.26), reason: e.key);
        expect(jump(s), lessThan(0.25 * 32767 * 2 * pi * e.value / 44100 + 2), reason: e.key);
        expect(s.reduce(max), lessThanOrEqualTo((0.25 * 32767).round()));
      }
    });

    test('an isochronic one is on and off as often as its name says, with soft edges', () {
      for (final e in isochronicTones.entries) {
        final s = samples(toneWav(builtInTone(e.key)!));
        // Loud or silent in each 2 ms; a pulse starts where it turns loud.
        const slice = 88;
        var on = true, starts = 0;
        for (var at = 0; at + slice <= s.length; at += slice) {
          var peak = 0;
          for (var i = at; i < at + slice; i++) {
            peak = max(peak, s[i].abs());
          }
          // A 200 Hz wave is silent for a moment too, so look for a good height or none at all.
          if (!on && peak > 2000) {
            on = true;
            starts++;
          } else if (on && peak < 40) {
            on = false;
          }
        }
        expect(starts, closeTo(e.value * 4, 1.01), reason: e.key);
        expect(jump(s), lessThan(0.25 * 32767 * 2 * pi * 200 / 44100 * 1.6), reason: '${e.key} no click');
      }
    });

    test('a binaural one has a frequency for each ear', () {
      final wav = toneWav(const ToneSpec(kind: ToneKind.binaural, carrier: 300, rate: 7.5));
      expect(ByteData.sublistView(wav).getUint16(22, Endian.little), 2);
      expect(heard(samples(wav, 0)), closeTo(296.25, 0.26));
      expect(heard(samples(wav, 1)), closeTo(303.75, 0.26));
    });

    test('square and triangle waves have the asked pitch, and square is made lower', () {
      for (final (shape, height) in [(ToneWave.square, 0.14), (ToneWave.triangle, 0.3)]) {
        final s = samples(toneWav(ToneSpec(carrier: 220, wave: shape)));
        expect(heard(s), closeTo(220, 0.26), reason: shape.name);
        expect(s.map((v) => v.abs()).reduce(max), closeTo(height * 32767, 60), reason: shape.name);
      }
    });
  });

  group('how a tone is described and kept', () {
    test('it is read back as it was', () {
      const spec = ToneSpec(kind: ToneKind.isochronic, carrier: 432, rate: 7.5, wave: ToneWave.triangle);
      final back = ToneSpec.parse(spec.encode())!;
      expect((back.kind, back.carrier, back.rate, back.wave), (spec.kind, 432.0, 7.5, spec.wave));
      expect(back.describe, 'A 432 Hz tone pulsing 7.5 times a second, triangle wave.');
    });

    test('out of range is brought within, nonsense is nothing', () {
      final high = ToneSpec.parse('tone:binaural:5000:90.2:sine')!;
      expect((high.carrier, high.rate), (ToneSpec.highest, 40.0));
      final low = const ToneSpec(carrier: 1, rate: 0).tidy;
      expect((low.carrier, low.rate), (ToneSpec.lowest, ToneSpec.slowest));
      for (final text in [null, '', '/kept/a.mp3', 'tone:pure:x:1:sine', 'tone:other:200:1:sine', 'tone:pure:200:1', 'tone:pure:NaN:1:sine']) {
        expect(ToneSpec.parse(text), isNull, reason: '$text');
      }
    });
  });

  group('your own tones', () {
    test('are made, played quietly and not evened, changed while playing, and remembered', () async {
      await c.setMaster(1);
      final id = await c.addTone('  Hum  ', const ToneSpec(carrier: 111));
      var s = c.state.sound(id)!;
      expect((s.name, s.category, s.available, s.own, s.headphones), ('Hum', ambienceCustomToneCategory, true, true, false));
      engine.levels['tone:pure:111:10.0:sine'] = (rms: 0.001, peak: 0.01);
      await c.setActive(id, true);
      expect(engine.voices[id], closeTo(0.4, 0.001));
      expect(engine.measured, isEmpty);

      await c.updateTone(id, const ToneSpec(kind: ToneKind.binaural, carrier: 250, rate: 6));
      expect(engine.paths[id], 'tone:binaural:250:6.0:sine');
      expect(engine.voices.keys, contains(id));
      expect(files.removed, ['tone:pure:111:10.0:sine']);
      expect(c.state.sound(id)!.headphones, isTrue);

      final again = make();
      await again.load();
      s = again.state.sound(id)!;
      expect((s.name, s.category, s.headphones), ('Hum', ambienceCustomToneCategory, true));
      expect(again.toneOf(id)!.carrier, 250);

      await c.removeFile(id);
      expect(c.state.sound(id), isNull);
      expect(engine.voices, isEmpty);
      expect(files.removed.last, 'tone:binaural:250:6.0:sine');
      again.dispose();
      c.dispose();
    });

    test('need a name, and two made in the same instant stay two', () async {
      await expectLater(c.addTone('  ', const ToneSpec()), throwsA(isA<AmbienceException>()));
      final fixed = AmbienceController(engine: engine, files: files, store: store, now: () => DateTime(2026));
      final a = await fixed.addTone('A', const ToneSpec());
      final b = await fixed.addTone('B', const ToneSpec());
      expect(a, isNot(b));
      expect(fixed.state.sounds.where((s) => s.category == ambienceCustomToneCategory), hasLength(2));
      fixed.dispose();
      c.dispose();
    });

    test('come back from a backup without a file, and no imported file is given to one', () async {
      final id = await c.addTone('Hum', const ToneSpec(carrier: 111));
      final saved = await c.exportData();
      expect(saved.files, isEmpty);
      expect(importTargets(c.state.sounds).where((s) => s.id == id), isEmpty);
      expect(importTargets(c.state.sounds).where((s) => solfeggioTones.containsKey(s.id)), isEmpty);

      final other = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore());
      final restored = await other.importData(saved.data, const {});
      expect(restored.sounds, 1);
      expect(other.state.sound(id)!.name, 'Hum');
      expect(other.toneOf(id)!.carrier, 111);
      other.dispose();
      c.dispose();
    });
  });

  group('on the screen', () {
    AmbienceOwner owner() => AmbienceOwner(
          pickFile: () async => '/d/box.mp3',
          addFile: c.addFile,
          addOwnSound: c.addOwnSound,
          removeFile: c.removeFile,
          setMaxVolume: c.setMaxVolume,
          rename: c.renameSound,
          setIcon: c.setIcon,
          organizer: c,
          addTone: c.addTone,
          updateTone: c.updateTone,
          toneOf: c.toneOf,
        );

    Widget app(Widget home) => MaterialApp(home: home);

    void phone(WidgetTester t, Size size) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    testWidgets('the editor gives what was chosen, and fits a small phone', (t) async {
      phone(t, const Size(320, 480));
      ToneChoice? got;
      await t.pumpWidget(app(Builder(
        builder: (context) => TextButton(onPressed: () async => got = await showToneEditor(context), child: const Text('go')),
      )));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tone-rate')), findsNothing, reason: 'a single tone has no rate');
      await t.tap(find.byKey(const Key('tone-kind-isochronic')));
      await t.pump();
      await t.tap(find.byKey(const Key('tone-carrier-more')));
      await t.pump();
      await t.tap(find.byKey(const Key('tone-carrier-more')));
      await t.pump();
      expect(find.text('Pitch: 202 Hz'), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('tone-rate-less')), 100, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const Key('tone-rate-less')));
      await t.pump();
      await t.scrollUntilVisible(find.byKey(const Key('tone-play')), 100, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const Key('tone-play')));
      await t.pumpAndSettle();
      expect(got!.name, 'Isochronic 202 Hz');
      expect((got!.spec.carrier, got!.spec.rate, got!.play), (202.0, 9.5, true));
      expect(t.takeException(), isNull);
      c.dispose();
    });

    testWidgets('a new tone is made from its page, shown, and changed from its menu', (t) async {
      phone(t, const Size(400, 900));
      await c.load();
      await t.pumpWidget(app(AmbienceView(controls: c, owner: owner(), title: 'Ambience')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('amb-title')));
      await t.pumpAndSettle();
      final group = find.byKey(const ValueKey('amb-cat-$ambienceCustomToneCategory'));
      await t.scrollUntilVisible(group, 200, scrollable: find.byType(Scrollable).last);
      await t.ensureVisible(group);
      await t.pumpAndSettle();
      await t.tap(group);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('amb-new-tone')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('tone-name')), 'Hum');
      await t.tap(find.byKey(const Key('tone-save')));
      await t.pumpAndSettle();
      final s = c.state.sounds.firstWhere((s) => s.name == 'Hum');
      expect(s.category, ambienceCustomToneCategory);
      expect(c.state.active, isEmpty, reason: 'saved only');

      await t.longPress(find.byKey(ValueKey('amb-sound-${s.id}')));
      await t.pumpAndSettle();
      expect(find.text('A tone of 200 Hz.'), findsOneWidget);
      expect(find.byKey(const Key('amb-replace')), findsNothing);
      expect(find.byKey(const Key('amb-rename')), findsOneWidget);
      await t.tap(find.byKey(const Key('amb-tone-change')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tone-kind-binaural')));
      await t.enterText(find.byKey(const Key('tone-name')), 'Hum two');
      await t.pump();
      await t.tap(find.byKey(const Key('tone-save')));
      await t.pumpAndSettle();
      expect(c.state.sound(s.id)!.name, 'Hum two');
      expect(c.toneOf(s.id)!.kind, ToneKind.binaural);
      expect(c.state.sound(s.id)!.headphones, isTrue);
      expect(t.takeException(), isNull);
      c.dispose();
    });
  });
}
