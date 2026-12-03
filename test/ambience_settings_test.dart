import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/widgets/empty_state.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'helpers/ambience_settings_helpers.dart';

void main() {
  late AmbienceController c;
  var imported = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    c = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: MemoryAmbienceStore());
    imported = 0;
  });

  AmbienceOwner owner() => AmbienceOwner(
        pickFile: () async => null,
        addFile: c.addFile,
        addOwnSound: c.addOwnSound,
        removeFile: c.removeFile,
        setMaxVolume: c.setMaxVolume,
        pickFolder: () async {
          imported++;
          return null;
        },
        musicOptions: () => (together: c.playTogether, stopSong: c.stopPausesSong),
        setMusicOptions: c.setMusicOptions,
        schedule: () => c.schedule,
        setSchedule: c.setSchedule,
        banners: AmbienceBanners(
          of: (group) => null,
          pick: () async => null,
          read: (path) async => throw UnimplementedError(),
          set: (group, png, framing, {newSource}) async {},
          remove: c.removeBanner,
        ),
      );

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await c.load();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c, owner: owner()))));
    await tester.pumpAndSettle();
  }

  void screenTest(String name, Future<void> Function(WidgetTester tester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await c.stop();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      c.dispose();
    });
  }

  group('the window', () {
    screenTest('opens from the menu, with the settings in groups that have plain names', (tester) async {
      await open(tester);
      await openAmbienceSettings(tester);
      expect(find.text('Ambience settings'), findsOneWidget);
      for (final group in ['Volume', 'Song and sounds', 'Bedtime', 'How it looks', 'Your sounds']) {
        expect(find.byKey(ValueKey('amb-settings-group-$group')), findsOneWidget, reason: group);
      }
      for (final key in ['amb-set-step', 'amb-set-max', 'amb-music-options', 'amb-set-schedule', 'amb-columns', 'amb-look', 'amb-fireflies']) {
        await tester.ensureVisible(find.byKey(Key(key)));
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
      // The menu keeps only what belongs to the page you are on.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-settings')), findsOneWidget);
      expect(find.byKey(const Key('amb-banner-edit')), findsOneWidget);
      for (final gone in ['amb-columns', 'amb-look', 'amb-fireflies', 'amb-import', 'amb-credits']) {
        expect(find.byKey(Key(gone)), findsNothing, reason: '$gone moved into the settings');
      }
    });

    screenTest('shows what each setting is now, and keeps it up to date', (tester) async {
      await open(tester);
      await openAmbienceSettings(tester);
      String sub(String key) => tester.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).at(1)).data!;
      await tester.ensureVisible(find.byKey(const Key('amb-columns')));
      expect(sub('amb-columns'), startsWith('Automatic'));
      await tester.tap(find.byKey(const Key('amb-columns')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-columns-2')));
      await tester.pumpAndSettle();
      expect(sub('amb-columns'), startsWith('2 in a row'));
      expect(sub('amb-set-step'), contains('5%'));
      expect(sub('amb-set-max'), startsWith('100%'));
    });

    screenTest('can be searched by what you would call a setting', (tester) async {
      await open(tester);
      await openAmbienceSettings(tester);
      await tester.enterText(find.byKey(const Key('amb-settings-search')), 'firefl');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-fireflies')), findsOneWidget);
      expect(find.byKey(const Key('amb-columns')), findsNothing);
      // A word that is only in the hidden words of a setting.
      await tester.enterText(find.byKey(const Key('amb-settings-search')), 'snap');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-set-step')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('amb-settings-search')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.byType(EmptyStateAnimation), findsOneWidget);
      expect(find.textContaining('No setting matches'), findsOneWidget);
      await tester.tap(find.byKey(const Key('amb-settings-search-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-columns')), findsOneWidget);
    });

    screenTest('a setting that shows its result on the page closes the window first', (tester) async {
      await open(tester);
      await inAmbienceSettings(tester, 'amb-import');
      expect(imported, 1);
      expect(find.text('Ambience settings'), findsNothing);
    });
  });

  group('from the other phone', () {
    Future<void> openRemote(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await c.load();
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c))));
      await tester.pumpAndSettle();
    }

    screenTest('has the settings that work from there, and none that need the files', (tester) async {
      await openRemote(tester);
      await openAmbienceSettings(tester);
      for (final group in ['Volume', 'Bedtime', 'How it looks']) {
        expect(find.byKey(ValueKey('amb-settings-group-$group')), findsOneWidget, reason: group);
      }
      expect(find.byKey(const ValueKey('amb-settings-group-Your sounds')), findsNothing);
      expect(find.byKey(const ValueKey('amb-settings-group-Song and sounds')), findsNothing);
      for (final gone in ['amb-set-list', 'amb-background', 'amb-import', 'amb-credits', 'amb-manage']) {
        expect(find.byKey(Key(gone)), findsNothing, reason: gone);
      }
    });

    screenTest('the loudest allowed and the bedtime are changed on the playing phone', (tester) async {
      await openRemote(tester);
      await inAmbienceSettings(tester, 'amb-set-max');
      await tester.drag(find.byKey(const Key('amb-max-slider')), const Offset(-400, 0));
      await tester.tap(find.byKey(const Key('amb-max-save')));
      await tester.pumpAndSettle();
      expect(c.state.maxVolume, lessThan(0.5));
      await tester.ensureVisible(find.byKey(const Key('amb-set-schedule')));
      expect(find.byKey(const Key('amb-set-schedule')), findsOneWidget);
    });
  });

  group('volume steps', () {
    Slider slider(WidgetTester tester, String key) => tester.widget<Slider>(find.byKey(Key(key)));

    Future<void> pick(WidgetTester tester, int n) async {
      await inAmbienceSettings(tester, 'amb-set-step');
      await tester.tap(find.byKey(Key('amb-step-$n')));
      await tester.pumpAndSettle();
      await backFromAmbienceSettings(tester);
    }

    screenTest('the sliders snap to 5 percent from the start', (tester) async {
      await open(tester);
      await c.setActive('white-noise', true);
      await tester.pumpAndSettle();
      expect(slider(tester, 'amb-master').divisions, 20);
      expect(slider(tester, 'amb-volume-white-noise').divisions, 20);
      // Dragged to somewhere, it ends on a multiple of 5.
      await tester.drag(find.byKey(const Key('amb-volume-white-noise')), const Offset(37, 0));
      await tester.pumpAndSettle();
      final v = c.state.active['white-noise']! * 100;
      expect(v % 5, closeTo(0, 0.001), reason: '$v');
    });

    screenTest('the step is chosen in the settings, kept, and applies to the other volumes too', (tester) async {
      await open(tester);
      await c.setActive('white-noise', true);
      await tester.pumpAndSettle();
      await pick(tester, 10);
      expect(slider(tester, 'amb-master').divisions, 10);
      expect(slider(tester, 'amb-volume-white-noise').divisions, 10);
      expect((await SharedPreferences.getInstance()).getInt('ambience_volume_step'), 10);
      await pick(tester, 0);
      expect(slider(tester, 'amb-master').divisions, isNull, reason: 'smooth');
      expect(slider(tester, 'amb-volume-white-noise').divisions, isNull);
      await pick(tester, 1);
      expect(slider(tester, 'amb-master').divisions, 100);
    });

    screenTest('a step kept earlier is used when Ambience opens', (tester) async {
      SharedPreferences.setMockInitialValues({'ambience_volume_step': 10});
      await open(tester);
      await c.setActive('white-noise', true);
      await tester.pumpAndSettle();
      expect(slider(tester, 'amb-master').divisions, 10);
    });

    screenTest('a step that is not one of the choices is ignored', (tester) async {
      SharedPreferences.setMockInitialValues({'ambience_volume_step': 7});
      await open(tester);
      expect(slider(tester, 'amb-master').divisions, 20);
    });
  });
}
