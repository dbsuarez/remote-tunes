import 'package:flutter/material.dart';
import 'helpers/ambience_settings_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

void main() {
  late FakeEngine engine;
  late MemoryAmbienceStore store;
  late AmbienceController c;

  AmbienceController make() => AmbienceController(engine: engine, files: FakeFiles(), store: store);

  setUp(() {
    engine = FakeEngine();
    store = MemoryAmbienceStore();
    c = make();
  });

  group('original volume', () {
    /// A faint sound of the owner's own, in a category.
    Future<(String, String)> faint() async {
      await c.setMaster(1);
      final doses = await c.createCategory('Doses');
      await c.addOwnSound('Alpha', '/d/alpha.mp3', category: doses);
      engine.levels['/kept/${c.state.sounds.firstWhere((s) => s.name == 'Alpha').id}.mp3'] = (rms: 0.02, peak: 0.1);
      return (c.state.sounds.firstWhere((s) => s.name == 'Alpha').id, doses);
    }

    test('a category set so plays its files as they are, without measuring them', () async {
      final (id, doses) = await faint();
      await c.setCategoryFlag(doses, ambienceFlagAsIs, true);
      await c.setActive(id, true);
      expect(engine.voices[id], closeTo(0.5, 0.001));
      expect(engine.measured, isEmpty);
      expect(c.state.sound(id)!.asIs, isTrue);
      expect(c.categories.firstWhere((x) => x.id == doses).asIs, isTrue);
      // Making it louder by hand still works.
      await c.setBoost(id, 1.5);
      expect(engine.voices[id], closeTo(0.75, 0.001));

      final again = make();
      await again.load();
      expect(again.state.sound(id)!.asIs, isTrue);
      again.dispose();
      c.dispose();
    });

    test('switching it while the sound plays changes how loud it is at once, both ways', () async {
      final (id, doses) = await faint();
      await c.setActive(id, true);
      final evened = engine.voices[id]!;
      expect(evened, greaterThan(1));
      await c.setSoundFlag(id, ambienceFlagAsIs, true);
      expect(engine.voices[id], closeTo(0.5, 0.001));
      await c.setSoundFlag(id, ambienceFlagAsIs, false);
      expect(engine.voices[id], closeTo(evened, 0.001));
      // Moving it into a category set so does the same.
      final plain = await c.createCategory('Plain');
      await c.setCategoryFlag(plain, ambienceFlagAsIs, true);
      await c.moveSound(id, plain);
      expect(engine.voices[id], closeTo(0.5, 0.001));
      await c.moveSound(id, doses);
      expect(engine.voices[id], closeTo(evened, 0.001));
      c.dispose();
    });

    test('one first played as it is gets measured when it is to be evened', () async {
      final (id, _) = await faint();
      await c.setSoundFlag(id, ambienceFlagAsIs, true);
      await c.setActive(id, true);
      expect(engine.measured, isEmpty);
      await c.setSoundFlag(id, ambienceFlagAsIs, false);
      expect(engine.measured, hasLength(1));
      expect(engine.voices[id], greaterThan(1));
      c.dispose();
    });
  });

  group('importing a folder', () {
    AmbienceOwner owner() => AmbienceOwner(
          pickFile: () async => null,
          addFile: c.addFile,
          addOwnSound: c.addOwnSound,
          removeFile: c.removeFile,
          setMaxVolume: c.setMaxVolume,
          setIcon: c.setIcon,
          organizer: c,
          pickFolder: () async => ['/f/Alpha.mp3', '/f/Beta.mp3', '/f/water_env_lake.mp3'],
        );

    Future<void> run(WidgetTester t, Future<void> Function(Future<void> Function(String key) tap) body) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await c.load();
      await t.pumpWidget(MaterialApp(home: AmbienceView(controls: c, owner: owner(), title: 'Ambience')));
      await t.pumpAndSettle();
      Future<void> tap(String key) async {
        await t.tap(find.byKey(Key(key)));
        await t.pumpAndSettle();
      }

      await inAmbienceSettings(t, 'amb-import');
      await body(tap);
      await c.stop();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      c.dispose();
    }

    String categoryOf(String name) => c.state.categoryName(c.state.sounds.firstWhere((s) => s.name == name).category);

    testWidgets('new sounds go to a category made on the spot; environments stay environments', (t) async {
      await run(t, (tap) async {
        expect(find.text('Put new sounds in'), findsOneWidget);
        expect(find.text(ambienceOwnCategory), findsOneWidget);
        await tap('amb-import-category');
        await tap('amb-move-to-new');
        await t.enterText(find.byKey(const Key('amb-category-name')), 'Doses');
        await tap('amb-category-save');
        expect(find.text('Doses'), findsOneWidget);
        await tap('amb-import-go');
        expect(categoryOf('Alpha'), 'Doses');
        expect(categoryOf('Beta'), 'Doses');
        expect(categoryOf('Lake'), ambienceEnvironmentCategory);
        expect(t.takeException(), isNull);
      });
    });

    testWidgets('left alone they go to My Sounds', (t) async {
      await run(t, (tap) async {
        await tap('amb-import-go');
        expect(categoryOf('Alpha'), ambienceOwnCategory);
      });
    });
  });
}
