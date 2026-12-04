import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart';
import 'package:remote_tunes/features/ambience/ambience_sbg.dart';
import 'package:remote_tunes/features/ambience/ambience_sbg_synth.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

String session(String name, {int minutes = 10, String extra = ''}) => '''
## $name
## $minutes Minutes
-SE
a: pink/30 300+10/20
b: pink/10 150+4/30
q: -
$extra
NOW a
+00:02:00 a ->
+00:${(minutes - 2).toString().padLeft(2, '0')}:00 b
+00:${minutes.toString().padLeft(2, '0')}:00 q
''';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  late FakeEngine engine;
  late FakeFiles files;
  late MemoryAmbienceStore store;
  late AmbienceController c;

  setUp(() {
    engine = FakeEngine();
    files = FakeFiles();
    store = MemoryAmbienceStore();
    c = AmbienceController(engine: engine, files: files, store: store);
  });
  tearDown(() async {
    await c.stop();
    c.dispose();
  });

  SbgSource at(String path, {String group = 'Sleep', String strength = 'Strong'}) => (path: path, group: group, strength: strength);

  Future<void> addFiles() async {
    files.sources['/s/Insomniac.sbg'] = bytes(session('Insomniac', minutes: 45));
    files.sources['/s/Nap.sbg'] = bytes(session('Nap', minutes: 20));
    files.sources['/s/Wake.sbg'] = bytes(session('Wake', minutes: 10));
    await c.importSbg([
      at('/s/Insomniac.sbg'),
      at('/s/Nap.sbg', strength: 'Moderate'),
      at('/s/Wake.sbg', group: 'Stimulant', strength: 'Strong'),
    ]);
  }

  group('importing', () {
    test('each file is read, filed under its group and strength, and listed with its length', () async {
      await c.load();
      files.sources['/s/Insomniac.sbg'] = bytes(session('Insomniac', minutes: 45));
      final r = await c.importSbg([at('/s/Insomniac.sbg')]);
      expect((r.added, r.updated, r.ignoredParts), (1, 0, 0));
      expect(r.failed, isEmpty);
      final info = c.state.sbg.single;
      expect((info.name, info.group, info.strength, info.minutes), ('Insomniac', 'Sleep', 'Strong', 45));
      expect(info.stages, 3, reason: 'three timed steps');
      expect(info.id, startsWith(sbgPrefix));
      final sound = c.state.sound(info.id)!;
      expect((sound.name, sound.category, sound.once, sound.available), ('Insomniac', ambienceSbgCategory, true, true));
      expect(files.written.keys.any((k) => k.endsWith('.sbg')), isTrue, reason: 'a copy is kept');
    });

    test('the same name in the same place is updated, not added again; another place is another session', () async {
      await addFiles();
      final before = c.state.sbg.length;
      files.sources['/s/Insomniac2.sbg'] = bytes(session('Insomniac', minutes: 30));
      final r = await c.importSbg([at('/s/Insomniac2.sbg')]);
      expect((r.added, r.updated), (0, 1));
      expect(c.state.sbg, hasLength(before));
      expect(c.state.sbg.firstWhere((s) => s.name == 'Insomniac').minutes, 30);
      final other = await c.importSbg([at('/s/Insomniac2.sbg', group: 'Other')]);
      expect(other.added, 1);
      expect(c.state.sbg, hasLength(before + 1));
    });

    test('two different files with one title in one import are two sessions (the second is called by its file name)', () async {
      await c.load();
      files.sources['/s/one.sbg'] = bytes(session('Same'));
      files.sources['/s/two.sbg'] = bytes(session('Same'));
      files.sources['/s/three.sbg'] = bytes(session('Same'));
      final r = await c.importSbg([at('/s/one.sbg'), at('/s/two.sbg'), at('/s/three.sbg')]);
      expect(r.added, 3);
      expect(c.state.sbg.map((i) => i.name).toSet(), {'Same', 'two', 'three'});
    });

    test('a file that cannot be read is listed with why, and the others carry on; parts that cannot play are counted', () async {
      await c.load();
      files.sources['/s/good.sbg'] = bytes(session('Good', extra: 'x: bell+5/10 white/20'));
      files.sources['/s/bad.sbg'] = bytes('this is not a session');
      files.sources['/s/empty.sbg'] = bytes('');
      files.sources['/s/binary.sbg'] = Uint8List.fromList([0, 1, 2, 255, 254, 3]);
      final r = await c.importSbg([at('/s/bad.sbg'), at('/s/good.sbg'), at('/s/empty.sbg'), at('/s/missing.sbg'), at('/s/binary.sbg')]);
      expect(r.added, 1);
      expect(r.failed.map((f) => f.file), ['bad.sbg', 'empty.sbg', 'missing.sbg', 'binary.sbg']);
      expect(r.failed.first.reason, contains('Cannot read the line'));
      expect(r.failed[1].reason, contains('no timed lines'));
      expect(r.failed[2].reason, contains('could not be read'));
      expect(r.ignoredParts, 2, reason: 'a bell and a white noise');
      expect(c.state.sbg.single.name, 'Good');
    });

    test('there is room for 300, and the rest are said not to fit', () async {
      await c.load();
      final sources = <SbgSource>[];
      for (var i = 0; i < 303; i++) {
        files.sources['/s/$i.sbg'] = bytes(session('S$i', minutes: 5));
        sources.add(at('/s/$i.sbg', group: 'G${i % 3}', strength: 'N$i'));
      }
      final r = await c.importSbg(sources);
      expect(r.added, AmbienceController.maxSbg);
      expect(r.failed, hasLength(3));
      expect(r.failed.first.reason, contains('room for 300'));
    });

    test('a name with no header falls back on the file name', () async {
      await c.load();
      files.sources['/s/My_Dose.SBG'] = bytes('a: 200+4/10\nq: -\nNOW a\n+05:00 q\n');
      await c.importSbg([at('/s/My_Dose.SBG', group: '', strength: '')]);
      expect(c.state.sbg.single.name, 'My_Dose');
      expect(c.state.sbg.single.group, 'Imported');
    });
  });

  group('pictures', () {
    test('a new session starts with the picture of its group (the same for the same group), and one that is updated keeps its own', () async {
      await addFiles();
      final byName = {for (final s in c.state.sbg) s.name: c.state.sound(s.id)!.icon};
      expect(byName['Insomniac'], sbgDefaultIcon('Sleep'));
      expect(byName['Nap'], byName['Insomniac'], reason: 'same group');
      expect(byName['Wake'], sbgDefaultIcon('Stimulant'));
      expect(sbgIcons, contains(sbgDefaultIcon('Sleep')));
      expect(sbgDefaultIcon('sleep'), sbgDefaultIcon('SLEEP'), reason: 'by the name, not the case');
      expect({for (final g in ['Sleep', 'Stimulant', 'Antianxiety', 'Sedative', 'Spiritual', 'Sexual']) sbgDefaultIcon(g)}.length, greaterThan(2), reason: 'groups differ');
      final id = c.state.sbg.firstWhere((s) => s.name == 'Insomniac').id;
      await c.setIcon(id, 'game:crown');
      files.sources['/s/Insomniac.sbg'] = bytes(session('Insomniac', minutes: 50));
      await c.importSbg([at('/s/Insomniac.sbg')]);
      expect(c.state.sound(id)!.icon, 'game:crown', reason: 'an update does not take the picture away');
    });

    test('changing a picture is kept; the usual one is that of the group again; a deleted session leaves nothing behind', () async {
      await addFiles();
      final id = c.state.sbg.firstWhere((s) => s.name == 'Wake').id;
      await c.setIcon(id, 'game:rocket');
      expect(c.state.sound(id)!.icon, 'game:rocket');
      final again = AmbienceController(engine: FakeEngine(), files: files, store: store);
      await again.load();
      expect(again.state.sound(id)!.icon, 'game:rocket');
      expect(AmbienceState.fromJson(again.state.toJson()).sound(id)!.icon, 'game:rocket', reason: 'the other phone sees it');
      again.dispose();
      await c.setIcon(id, null);
      expect(c.state.sound(id)!.icon, sbgDefaultIcon('Stimulant'));
      await c.deleteSbg([id]);
      final after = AmbienceController(engine: FakeEngine(), files: files, store: store);
      await after.load();
      expect(after.state.sound(id), isNull);
      after.dispose();
    });
  });

  group('playing', () {
    test('a session is made as it plays, from its file, once, quietly, with its length', () async {
      await addFiles();
      final id = c.state.sbg.firstWhere((s) => s.name == 'Insomniac').id;
      await c.setActive(id, true);
      final synth = engine.streams[id]! as SbgSynth;
      expect(synth.session.name, 'Insomniac');
      expect(synth.totalSeconds, 45 * 60);
      expect(engine.onceOnly, contains(id));
      expect(c.state.active[id], 0.4, reason: 'tones start lower');
      expect(c.state.playing, isTrue);
      expect(engine.measured, isEmpty, reason: 'its loudness is not measured: it is made');
      await c.setActive(id, false);
      expect(engine.voices, isEmpty);
    });

    test('one session plays at a time: starting another puts the first out', () async {
      await addFiles();
      final a = c.state.sbg.firstWhere((s) => s.name == 'Insomniac').id, b = c.state.sbg.firstWhere((s) => s.name == 'Nap').id;
      await c.setActive(a, true);
      await c.setActive(b, true);
      expect(c.state.active.keys, [b]);
      expect(engine.voices.keys, [b]);
    });

    test('it plays beside a journey and the sounds, which are not put out', () async {
      await addFiles();
      await c.setActive('white-noise', true);
      final a = c.state.sbg.first.id;
      await c.setActive(a, true);
      expect(c.state.active.keys, containsAll(['white-noise', a]));
    });

    test('a preview is the whole session squeezed into about a minute and a half, and Stop ends it', () async {
      await addFiles();
      final id = c.state.sbg.firstWhere((s) => s.name == 'Insomniac').id;
      await c.previewSbg(id);
      expect((engine.streams[id]! as SbgSynth).totalSeconds, closeTo(sbgTrialSeconds, 1e-6));
      await c.stop();
      expect(c.state.active, isEmpty);
      // Played again it is the whole session.
      await c.setActive(id, true);
      expect((engine.streams[id]! as SbgSynth).totalSeconds, 45 * 60);
    });

    test('a preview that is switched off is not left for the next play', () async {
      await addFiles();
      final id = c.state.sbg.first.id;
      await c.previewSbg(id);
      await c.setActive(id, false);
      await c.setActive(id, true);
      expect((engine.streams[id]! as SbgSynth).totalSeconds, greaterThan(sbgTrialSeconds + 1));
      await expectLater(c.previewSbg('sbg-nothing'), throwsA(isA<AmbienceException>()));
    });

    test('when it has played to its end it switches itself off', () async {
      await addFiles();
      final id = c.state.sbg.first.id;
      await c.setActive(id, true);
      engine.ended?.call(id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.active, isEmpty);
      expect(c.state.playing, isFalse);
    });

    test('a file that has gone says so and plays nothing', () async {
      await addFiles();
      final id = c.state.sbg.first.id;
      files.written.clear();
      await c.setActive(id, true);
      expect(c.state.error, contains("couldn't be played"));
      expect(engine.voices, isEmpty);
    });

    test('what the file says about itself can be read', () async {
      await addFiles();
      final id = c.state.sbg.firstWhere((s) => s.name == 'Nap').id;
      expect(await c.sbgNotes(id), ['Nap', '20 Minutes']);
      expect(await c.sbgNotes('sbg-nothing'), isEmpty);
    });
  });

  group('keeping and taking away', () {
    test('the list is kept between runs and travels to the other phone', () async {
      await addFiles();
      final other = AmbienceController(engine: FakeEngine(), files: files, store: store);
      await other.load();
      expect(other.state.sbg.map((s) => s.name), c.state.sbg.map((s) => s.name));
      final sent = AmbienceState.fromJson(c.state.toJson());
      expect(sent.sbg.map((s) => (s.name, s.group, s.strength, s.minutes)), c.state.sbg.map((s) => (s.name, s.group, s.strength, s.minutes)));
      // A damaged entry is dropped, not a crash.
      final json = c.state.toJson();
      json['sbg'] = [...(json['sbg'] as List), 5, {'id': 'rain'}, {'id': 'sbg-x', 'name': ''}, 'x'];
      expect(AmbienceState.fromJson(json).sbg, hasLength(3));
      other.dispose();
    });

    test('some are deleted with their files, a playing one stops, and the rest stay', () async {
      await addFiles();
      final ids = [for (final s in c.state.sbg) s.id];
      await c.setActive(ids.first, true);
      await c.deleteSbg([ids.first, ids[1]]);
      expect(c.state.sbg.map((s) => s.id), [ids[2]]);
      expect(c.state.active, isEmpty);
      expect(engine.voices, isEmpty);
      expect(files.removed.where((r) => r.endsWith('.sbg')), hasLength(2));
      expect(c.state.sounds.any((s) => s.id == ids.first), isFalse);
      await c.deleteSbg(['sbg-nothing']);
      await c.deleteSbg([ids[2]]);
      expect(c.state.sbg, isEmpty);
    });
  });
}
