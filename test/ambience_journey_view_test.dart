import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_icons.dart';
import 'package:remote_tunes/features/ambience/ambience_journey.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'helpers/ambience_settings_helpers.dart';

void main() {
  late FakeEngine engine;
  late FakeFiles files;
  late AmbienceController c;
  late _Storage storage;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAmbienceIcons();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = FakeEngine();
    files = FakeFiles();
    c = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore());
    storage = _Storage();
  });

  AmbienceOwner owner() => AmbienceOwner(
        journeyStorage: storage,
        pickFile: () async => null,
        addFile: c.addFile,
        addOwnSound: c.addOwnSound,
        removeFile: c.removeFile,
        setMaxVolume: c.setMaxVolume,
      );

  Future<void> open(WidgetTester tester, {bool owned = true}) async {
    tester.view.physicalSize = const Size(420, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await c.load();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c, owner: owned ? owner() : null))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('amb-title')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('amb-cat-Journeys')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amb-cat-Journeys')));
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

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

  group('the Journeys page', () {
    screenTest('a card for each journey, with its length, its beat arc and what is underneath', (tester) async {
      await open(tester);
      for (final j in journeys) {
        expect(find.byKey(Key('journey-card-${j.id}')), findsOneWidget, reason: j.name);
      }
      expect(text(tester, 'journey-summary-journey-build'), '30 min · 4 → 10 → 4 Hz · Rain');
      expect(text(tester, 'journey-summary-journey-quick-spark'), '15 min · 6 → 12 → 6 Hz');
      for (var i = 0; i < 5; i++) {
        expect(find.byKey(Key('journey-phase-journey-build-$i')), findsOneWidget);
      }
      expect(find.byKey(const Key('journey-now-journey-build')), findsNothing, reason: 'nothing plays yet');
    });

    screenTest('tapping a stage says what changes in it, and why', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('journey-phase-journey-build-1')));
      await tester.pumpAndSettle();
      expect(find.text('Build (2–10 min)'), findsOneWidget);
      expect(find.text('Beat ramps 4 Hz → 10 Hz'), findsOneWidget);
      expect(find.text('Volume ramps 0.2 → 0.5'), findsOneWidget);
      expect(find.text('Rain fades in'), findsOneWidget);
      expect(find.textContaining('Climb gradually'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('journey-phase-journey-build-2')));
      await tester.pumpAndSettle();
      expect(find.text('Beat holds at 10 Hz'), findsOneWidget);
      expect(find.text('Rain is fully in'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    screenTest('Play makes the sound first (with its progress), then plays; the live values follow the curve; Stop ends it', (tester) async {
      await open(tester);
      final gate = files.prepareGate = Completer<void>();
      await tester.tap(find.byKey(const Key('journey-play-journey-build')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('journey-making-journey-build')), findsOneWidget);
      expect(find.textContaining('Making the sound'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('journey-play-journey-build'))).onPressed, isNull, reason: 'not twice');
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-making-journey-build')), findsNothing);
      expect(engine.voices.keys, contains('journey-build'));
      expect(find.byKey(const Key('journey-stop-journey-build')), findsOneWidget);
      // Half way up the build: 6 minutes in (24 minutes left).
      engine.remaining = const Duration(minutes: 24);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('Currently: Build (2–10 min)'), findsOneWidget);
      expect(text(tester, 'journey-beat'), 'Beat: 7 Hz (ramping)');
      expect(text(tester, 'journey-volume'), 'Volume: 0.35 (ramping)');
      expect(find.byKey(const Key('journey-ambient')), findsOneWidget);
      // In the peak.
      engine.remaining = const Duration(minutes: 15);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('Currently: Peak (10–20 min)'), findsOneWidget);
      expect(text(tester, 'journey-beat'), 'Beat: 10 Hz');
      await tester.tap(find.byKey(const Key('journey-stop-journey-build')));
      await tester.pumpAndSettle();
      expect(c.state.active.keys, isNot(contains('journey-build')));
      expect(find.byKey(const Key('journey-now-journey-build')), findsNothing);
    });

    screenTest('the tone is a switch on the page, kept, with a note on what each needs', (tester) async {
      await open(tester);
      expect(find.textContaining('Binaural needs stereo headphones'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-tone-isochronic')));
      await tester.pumpAndSettle();
      expect(c.state.journeyTone, JourneyTone.isochronic);
      expect(find.textContaining('also works on the speaker'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-play-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(files.prepared.single, 'journey-quick-spark|journey:isochronic');
    });

    screenTest('on the other phone it is the same page', (tester) async {
      await open(tester, owned: false);
      expect(find.byKey(const Key('journey-card-journey-deep-dive')), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-play-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(engine.voices.keys, contains('journey-quick-spark'));
    });

    screenTest('a journey that is being made shows its progress on its tile too', (tester) async {
      await c.load();
      tester.view.physicalSize = const Size(420, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c, owner: owner()))));
      await tester.pumpAndSettle();
      final gate = files.prepareGate = Completer<void>();
      await tester.ensureVisible(find.byKey(const Key('amb-sound-journey-build')));
      await tester.tap(find.byKey(const Key('amb-sound-journey-build')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('amb-making-journey-build')), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('amb-making-journey-build')), findsNothing);
    });
  });

  group('the settings', () {
    Future<void> openSettings(WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('amb-title')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-cat-Rain')).first);
      await tester.pumpAndSettle();
      await openAmbienceSettings(tester);
    }

    screenTest('the tone is chosen there too', (tester) async {
      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('amb-set-journey-tone')));
      expect(find.text('Binaural (headphones)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('amb-set-journey-tone')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-set-journey-isochronic')));
      await tester.pumpAndSettle();
      expect(c.state.journeyTone, JourneyTone.isochronic);
    });

    screenTest('made journeys are listed one by one, with what each is, and the chosen ones are deleted', (tester) async {
      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('amb-set-journey-files')));
      expect(find.textContaining('3 saved, 230 MB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('amb-set-journey-files')));
      await tester.pumpAndSettle();
      expect(find.text('Made journeys'), findsWidgets);
      expect(find.text('Quick Spark · Binaural'), findsOneWidget);
      expect(find.text('Build · Isochronic'), findsOneWidget);
      expect(find.text('Made by an older version'), findsOneWidget);
      expect(find.textContaining('76 MB'), findsOneWidget);
      expect(text(tester, 'made-total'), startsWith('3 made, 230 MB together'));
      expect(tester.widget<FilledButton>(find.byKey(const Key('made-delete'))).onPressed, isNull, reason: 'nothing ticked');
      await tester.tap(find.byKey(const Key('made-row-quick-spark-aaaa1111.wav')));
      await tester.tap(find.byKey(const Key('made-row-old-ffff0000.wav')));
      await tester.pumpAndSettle();
      expect(find.text('Delete 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('made-delete')));
      await tester.pumpAndSettle();
      expect(find.textContaining('This frees 77 MB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('made-delete-yes')));
      await tester.pumpAndSettle();
      expect(storage.deleted, {'quick-spark-aaaa1111.wav', 'old-ffff0000.wav'});
      expect(find.byKey(const Key('made-row-build-bbbb2222.wav')), findsOneWidget, reason: 'the one not ticked stays');
      expect(find.byKey(const Key('made-row-quick-spark-aaaa1111.wav')), findsNothing);
      // Back in the settings the line is up to date.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('1 saved, 153 MB'), findsOneWidget);
    });

    screenTest('All ticks them all, and with none made it says so', (tester) async {
      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('amb-set-journey-files')));
      await tester.tap(find.byKey(const Key('amb-set-journey-files')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('made-select-all')));
      await tester.pumpAndSettle();
      expect(find.text('Delete 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('made-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('made-delete-yes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('made-empty')), findsOneWidget);
      expect(storage.files, isEmpty);
    });
  });
}

class _Storage implements JourneyStorage {
  final files = <MadeJourney>[
    MadeJourney(file: 'quick-spark-aaaa1111.wav', name: 'Quick Spark', tone: JourneyTone.binaural, bytes: 76 * 1024 * 1024, used: DateTime.now()),
    MadeJourney(file: 'build-bbbb2222.wav', name: 'Build', tone: JourneyTone.isochronic, bytes: 153 * 1024 * 1024, used: DateTime.now().subtract(const Duration(days: 3))),
    MadeJourney(file: 'old-ffff0000.wav', name: 'Made by an older version', tone: null, bytes: 1024 * 1024, used: DateTime(2026)),
  ];
  final deleted = <String>{};

  @override
  Future<List<MadeJourney>> list() async => [...files];

  @override
  Future<void> delete(Iterable<String> names) async {
    deleted.addAll(names);
    files.removeWhere((m) => names.contains(m.file));
  }
}

