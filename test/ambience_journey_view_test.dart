import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart' show AmbienceMusic;
import 'package:remote_tunes/features/ambience/ambience_icons.dart';
import 'package:remote_tunes/features/ambience/ambience_journey.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_builder.dart';
import 'package:remote_tunes/features/ambience/ambience_journey_goals.dart' show feelingJourneys;
import 'package:remote_tunes/features/ambience/ambience_journey_synth.dart' show JourneySynth;
import 'package:remote_tunes/features/ambience/ambience_journey_view.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'helpers/ambience_settings_helpers.dart';

/// Scrolls the Journeys page until [finder] is there (the cards are built as they come into view).
Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    return;
  }
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.descendant(of: find.byKey(const PageStorageKey('amb-list-journeys')), matching: find.byType(Scrollable)).first,
  );
  await tester.pumpAndSettle();
}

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
        setIcon: c.setIcon,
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

    screenTest('under Sessions the four, and under By feeling a card for each feeling', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('journey-sessions')), findsOneWidget);
      expect(find.byKey(const Key('journey-feelings')), findsOneWidget);
      for (final j in feelingJourneys) {
        await reveal(tester, find.byKey(Key('journey-card-${j.id}')));
        expect(find.byKey(Key('journey-card-${j.id}')), findsOneWidget, reason: j.name);
      }
      expect(text(tester, 'journey-summary-journey-feel-focus'), '25 min · 8 → 14 → 10 Hz');
      expect(text(tester, 'journey-summary-journey-feel-sleep'), '45 min · 6 → 1.5 Hz · Rain');
      expect(text(tester, 'journey-summary-journey-feel-energise'), '15 min · 10 → 18 → 11 Hz');
      await reveal(tester, find.byKey(const Key('journey-phase-journey-feel-warm-1')));
      await tester.tap(find.byKey(const Key('journey-phase-journey-feel-warm-1')));
      await tester.pumpAndSettle();
      expect(find.text('Build (2.7–10.7 min)'), findsNothing);
      expect(find.textContaining('Beat ramps 7 Hz → 9 Hz'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    screenTest('a feeling plays like any journey, and the same tone switch applies', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('journey-tone-isochronic')));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('journey-play-journey-feel-focus')));
      await tester.tap(find.byKey(const Key('journey-play-journey-feel-focus')));
      await tester.pumpAndSettle();
      expect(files.prepared.single, 'journey-feel-focus|journey:isochronic:528');
      expect(engine.voices.keys, contains('journey-feel-focus'));
      engine.remaining = const Duration(minutes: 12);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-now-journey-feel-focus')), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-stop-journey-feel-focus')));
      await tester.pumpAndSettle();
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
      expect(files.prepared.single, 'journey-quick-spark|journey:isochronic:528');
    });

    screenTest('Solfeggio: the steady tone is chosen on the page, and the card says it is steady', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('journey-hz')), findsNothing);
      await tester.tap(find.byKey(const Key('journey-tone-solfeggio')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-hz')), findsOneWidget);
      expect(find.text('Balance · 528 Hz'), findsOneWidget);
      expect(text(tester, 'journey-summary-journey-build'), '30 min · steady 528 Hz · Rain');
      await tester.tap(find.byKey(const Key('journey-hz')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change · 417 Hz').last);
      await tester.pumpAndSettle();
      expect(c.state.journeyHz, 417);
      await tester.tap(find.byKey(const Key('journey-play-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(files.prepared.single, 'journey-quick-spark|journey:solfeggio:417');
      engine.remaining = const Duration(minutes: 10);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(text(tester, 'journey-beat'), 'Tone: 417 Hz (steady)');
      await tester.tap(find.byKey(const Key('journey-phase-journey-quick-spark-1')));
      await tester.pumpAndSettle();
      expect(find.text('One steady tone: the beat is not used.'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    screenTest('the way a journey is made is a switch on the page, and in the settings', (tester) async {
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-live')));
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('journey-live'))).value, isFalse);
      expect(find.textContaining('made once and kept in a file'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-live')));
      await tester.pumpAndSettle();
      expect(c.state.journeyLive, isTrue);
      expect(find.textContaining('nothing is kept'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-play-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(engine.streams.keys, ['journey-quick-spark']);
      expect(files.prepared, isEmpty);
      expect(find.byKey(const Key('journey-making-journey-quick-spark')), findsNothing, reason: 'nothing to wait for');
      await tester.tap(find.byKey(const Key('journey-stop-journey-quick-spark')));
      await tester.pumpAndSettle();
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

  group('making your own', () {
    screenTest('a new journey: a name, a length, a stage changed, saved, and it plays and is listed under Yours', (tester) async {
      await c.addFile('rain', '/down/rain.mp3');
      await open(tester);
      expect(find.byKey(const Key('journey-yours')), findsNothing);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      expect(text(tester, 'jb-summary'), '30 min · 4 → 10 → 4 Hz');
      await tester.enterText(find.byKey(const Key('jb-name')), 'Evening');
      // A shorter one: 15 minutes.
      await tester.drag(find.byKey(const Key('jb-duration')), const Offset(-120, 0));
      await tester.pumpAndSettle();
      final minutes = int.parse(RegExp(r'\d+').firstMatch(text(tester, 'jb-duration-text'))!.group(0)!);
      expect(minutes, lessThan(30));
      // The sound underneath.
      await tester.tap(find.byKey(const Key('jb-ambient')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Morning Rain').last);
      await tester.pumpAndSettle();
      expect(text(tester, 'jb-summary'), contains('Morning Rain'));
      // The peak stage reaches 14 Hz.
      await tester.tap(find.descendant(of: find.byType(JourneyStepper), matching: find.byType(InkWell)).at(2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('jb-beat-to')), findsOneWidget);
      await tester.drag(find.byKey(const Key('jb-beat-to')), const Offset(300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jb-stage-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jb-save')));
      await tester.pumpAndSettle();
      final own = c.state.ownJourneys.single;
      expect(own.name, 'Evening');
      expect(own.totalMinutes, minutes);
      expect(own.ambientSoundId, 'rain');
      expect(own.stages[2].beat.$2, greaterThan(10), reason: 'the peak was raised');
      expect(own.stages[3].beat.$1, own.stages[2].beat.$2, reason: 'the next stage meets it');
      expect(find.byKey(const Key('journey-yours')), findsOneWidget);
      await reveal(tester, find.byKey(Key('journey-card-${own.id}')));
      expect(text(tester, 'journey-summary-${own.id}'), startsWith('$minutes min'));
      // It plays like the others.
      await tester.tap(find.byKey(Key('journey-play-${own.id}')));
      await tester.pumpAndSettle();
      expect(engine.voices.keys, contains(own.id));
      await tester.tap(find.byKey(Key('journey-stop-${own.id}')));
      await tester.pumpAndSettle();
    });

    screenTest('start from a feeling: one tap shapes the five stages, the name follows unless you typed your own', (tester) async {
      await c.addFile('rain', '/down/rain.mp3');
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      for (final id in ['sleep', 'calm', 'warm', 'uplift', 'focus', 'energise']) {
        expect(find.byKey(Key('jb-goal-$id')), findsOneWidget, reason: id);
      }
      await tester.ensureVisible(find.byKey(const Key('jb-goal-focus')));
      await tester.tap(find.byKey(const Key('jb-goal-focus')));
      await tester.pumpAndSettle();
      expect(text(tester, 'jb-summary'), '30 min · 8 → 14 → 10 Hz');
      expect(tester.widget<TextField>(find.byKey(const Key('jb-name'))).controller!.text, 'Focus');
      expect(text(tester, 'jb-goal-note'), contains('8 → 14 → 10 Hz'));
      // A name of your own is kept when another feeling is tapped.
      await tester.enterText(find.byKey(const Key('jb-name')), 'My evening');
      await tester.ensureVisible(find.byKey(const Key('jb-goal-sleep')));
      await tester.tap(find.byKey(const Key('jb-goal-sleep')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('jb-name'))).controller!.text, 'My evening');
      expect(text(tester, 'jb-summary'), '30 min · 6 → 1.5 Hz · Morning Rain');
      // Everything can still be changed: the stage sheet says what a beat is like.
      await tester.tap(find.descendant(of: find.byType(JourneyStepper), matching: find.byType(InkWell)).at(2));
      await tester.pumpAndSettle();
      expect(text(tester, 'jb-beat-to-text'), 'Beat at the end: 1.5 Hz · very slow, deepest rest');
      await tester.tap(find.byKey(const Key('jb-stage-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jb-save')));
      await tester.pumpAndSettle();
      final own = c.state.ownJourneys.single;
      expect(own.name, 'My evening');
      expect(own.stages[2].beat, (1.5, 1.5));
    });

    screenTest('the sounds to put under it are in alphabetical order, with Music only when the player has a song', (tester) async {
      await c.addFile('rain', '/down/rain.mp3');
      await c.addFile('wind', '/down/wind.mp3');
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jb-ambient')));
      await tester.pumpAndSettle();
      // The chosen one shows twice, so each name is taken once.
      final names = <String>{
        for (final t in tester.widgetList<Text>(find.descendant(of: find.byType(DropdownMenuItem<String?>), matching: find.byType(Text)))) t.data!,
      }.toList();
      expect(names.first, 'Nothing');
      expect(names.contains('Music (the song in the player)'), isFalse, reason: 'no song in the player');
      final sounds = names.skip(1).toList();
      expect(sounds, [...sounds]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));
      expect(sounds, containsAll(['Light Wind', 'Morning Rain']));
      expect(sounds.indexOf('Light Wind'), lessThan(sounds.indexOf('Morning Rain')));
      expect(sounds.indexOf('Brown Noise'), lessThan(sounds.indexOf('Gray Noise')));
    });

    screenTest('Music can be chosen when the player has a song', (tester) async {
      c.dispose();
      final player = _Song();
      c = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore(), music: player);
      player.ambience = c;
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jb-ambient')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music (the song in the player)').last);
      await tester.pumpAndSettle();
      expect(text(tester, 'jb-summary'), '30 min · 4 → 10 → 4 Hz · Music');
      await tester.tap(find.byKey(const Key('jb-save')));
      await tester.pumpAndSettle();
      expect(c.state.ownJourneys.single.ambientSoundId, journeyMusicId);
      expect(text(tester, 'journey-summary-${c.state.ownJourneys.single.id}'), endsWith('· Music'));
    });

    screenTest('the picture of a journey can be changed from its menu, presets too', (tester) async {
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-menu-journey-build')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-build')));
      await tester.pumpAndSettle();
      expect(find.text('Change the picture'), findsOneWidget);
      expect(find.text('Edit'), findsNothing, reason: 'a preset is not edited');
      expect(find.text('Delete'), findsNothing);
      await tester.tap(find.text('Change the picture'));
      await tester.pumpAndSettle();
      expect(find.text('Change the picture of Build'), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'the pictures to choose from');
    });

    screenTest('Preview plays a short version while you build, and stops when you save', (tester) async {
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('jb-preview')));
      expect(find.text('Preview'), findsOneWidget);
      expect(text(tester, 'jb-preview-note'), contains('squeezed into about a minute and a half'));
      await tester.tap(find.byKey(const Key('jb-preview')));
      await tester.pumpAndSettle();
      expect(engine.streams.keys, [journeyPreviewId]);
      expect((engine.streams.values.single as JourneySynth).journey.totalSeconds, closeTo(90, 1e-6));
      expect(files.prepared, isEmpty);
      expect(find.text('Stop the preview'), findsOneWidget);
      expect(text(tester, 'jb-preview-note'), startsWith('Playing the five stages'));
      await tester.tap(find.byKey(const Key('jb-preview')));
      await tester.pumpAndSettle();
      expect(c.state.active, isEmpty);
      expect(find.text('Preview'), findsOneWidget);
      // Saving while it plays stops it.
      await tester.tap(find.byKey(const Key('jb-preview')));
      await tester.pumpAndSettle();
      expect(c.state.active.keys, [journeyPreviewId]);
      await tester.ensureVisible(find.byKey(const Key('jb-save')));
      await tester.tap(find.byKey(const Key('jb-save')));
      await tester.pumpAndSettle();
      expect(c.state.active, isEmpty);
      expect(c.state.ownJourneys, hasLength(1));
    });

    screenTest('a preview that is left by going back stops too', (tester) async {
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('jb-preview')));
      await tester.tap(find.byKey(const Key('jb-preview')));
      await tester.pumpAndSettle();
      expect(c.state.active.keys, [journeyPreviewId]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(c.state.active, isEmpty);
      expect(c.state.ownJourneys, isEmpty);
    });

    screenTest('the sound under a journey that comes with the app: change it, see it said, restore the usual', (tester) async {
      await c.addFile('rain', '/down/rain.mp3');
      await open(tester);
      expect(text(tester, 'journey-summary-journey-quick-spark'), '15 min · 6 → 12 → 6 Hz');
      await reveal(tester, find.byKey(const Key('journey-menu-journey-quick-spark')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(find.text('Restore'), findsNothing);
      await tester.tap(find.text('Change the sound underneath'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-under-restore')), findsNothing, reason: 'nothing changed yet');
      expect(find.text('Nothing (usual)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-under-rain')));
      await tester.pumpAndSettle();
      expect(c.state.journeyUnder, {'journey-quick-spark': 'rain'});
      expect(text(tester, 'journey-summary-journey-quick-spark'), '15 min · 6 → 12 → 6 Hz · Morning Rain (changed)');
      await tester.tap(find.byKey(const Key('journey-menu-journey-quick-spark')));
      await tester.pumpAndSettle();
      expect(find.text('Change or restore the sound underneath'), findsOneWidget);
      await tester.tap(find.text('Change or restore the sound underneath'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-under-restore')), findsOneWidget);
      expect(find.text('Restore the usual: nothing'), findsOneWidget);
      await tester.tap(find.byKey(const Key('journey-under-restore')));
      await tester.pumpAndSettle();
      expect(c.state.journeyUnder, isEmpty);
      expect(text(tester, 'journey-summary-journey-quick-spark'), '15 min · 6 → 12 → 6 Hz');
    });

    screenTest('a preset can have nothing under it, and a feeling can have the song', (tester) async {
      final player = _Song();
      c.dispose();
      c = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore(), music: player);
      player.ambience = c;
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-menu-journey-build')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-build')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the sound underneath'));
      await tester.pumpAndSettle();
      expect(find.text('Morning Rain (usual)'), findsNothing, reason: 'no rain file here: not offered');
      await tester.tap(find.byKey(const Key('journey-under-nothing')));
      await tester.pumpAndSettle();
      expect(text(tester, 'journey-summary-journey-build'), '30 min · 4 → 10 → 4 Hz (changed)');
      await reveal(tester, find.byKey(const Key('journey-menu-journey-feel-warm')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-feel-warm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the sound underneath'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('journey-under-music')));
      await tester.pumpAndSettle();
      expect(text(tester, 'journey-summary-journey-feel-warm'), '20 min · 7 → 9 → 6 Hz · Music (changed)');
    });

    screenTest('one can be changed and deleted from its menu', (tester) async {
      await c.load();
      await c.saveJourney(newJourney('journey-own-9'));
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-menu-journey-own-9')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-own-9')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit journey'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('jb-name')), 'Renamed');
      await tester.tap(find.byKey(const Key('jb-save')));
      await tester.pumpAndSettle();
      expect(c.state.ownJourneys.single.name, 'Renamed');
      await reveal(tester, find.byKey(const Key('journey-menu-journey-own-9')));
      await tester.tap(find.byKey(const Key('journey-menu-journey-own-9')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('journey-delete-yes')));
      await tester.pumpAndSettle();
      expect(c.state.ownJourneys, isEmpty);
      expect(find.byKey(const Key('journey-card-journey-own-9')), findsNothing);
    });

    screenTest('backing out of the builder saves nothing', (tester) async {
      await open(tester);
      await reveal(tester, find.byKey(const Key('journey-new')));
      await tester.tap(find.byKey(const Key('journey-new')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(c.state.ownJourneys, isEmpty);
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

class _Song implements AmbienceMusicLink {
  @override
  AmbienceMusic get now => const AmbienceMusic(title: 'Song', playing: false, volume: 0.8);
  AmbienceController? ambience;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> setVolume(double v) async {}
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

