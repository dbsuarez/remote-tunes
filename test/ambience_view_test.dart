import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/core/widgets/empty_state.dart';
import 'package:remote_tunes/features/ambience/ambience_fireflies.dart';
import 'package:remote_tunes/features/ambience/ambience_icons.dart';
import 'package:remote_tunes/features/ambience/ambience_models.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;
import 'helpers/ambience_settings_helpers.dart';

void main() {
  late FakeEngine engine;
  late AmbienceController c;
  String? picked;
  List<String>? folder;
  var inFolder = <String>[];

  // Read before any screen asks, outside the tests' pretend time.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAmbienceIcons();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = FakeEngine();
    c = AmbienceController(engine: engine, files: FakeFiles(), store: MemoryAmbienceStore());
    picked = '/down/rain-loop.mp3';
    inFolder = [];
  });

  AmbienceOwner owner() => AmbienceOwner(
        pickFolder: () async => folder,
        setIcon: c.setIcon,
        setBoost: c.setBoost,
        watchedFolder: () => c.watchedFolder,
        watchFolder: c.setWatchedFolder,
        checkFolder: () async => c.watchedFolder == null ? const [] : c.connectNew(inFolder),
        pickFile: () async => picked,
        addFile: c.addFile,
        addOwnSound: c.addOwnSound,
        removeFile: c.removeFile,
        setMaxVolume: c.setMaxVolume,
      );

  Future<void> open(WidgetTester tester,
      {bool owned = true, Size size = const Size(400, 3200), bool enabled = true, bool bare = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await c.load();
    final view = AmbienceView(controls: c, owner: owned ? owner() : null, enabled: enabled);
    await tester.pumpWidget(MaterialApp(home: bare ? view : Scaffold(body: view)));
    await tester.pump();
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

  Future<void> tap(WidgetTester tester, String key) async {
    // Some are in the settings (menu at the top right, then Settings).
    if (const {'amb-import', 'amb-check', 'amb-unwatch'}.contains(key)) return inAmbienceSettings(tester, key);
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> sound(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(ValueKey('amb-sound-$id')));
    await tester.pumpAndSettle();
  }

  Future<void> category(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const Key('amb-title')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(ValueKey('amb-cat-$name')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('amb-cat-$name')));
    await tester.pumpAndSettle();
  }

  String title(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('amb-title-text'))).data!;

  String status(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('amb-status'))).data!;

  group('importing a folder', () {
    setUp(() => folder = ['/f/Rain.wav', '/f/Campfire.mp3', '/f/Peaceful Lake.mp3', '/f/notes.txt']);

    Future<void> choose(WidgetTester tester, String file, String target) async {
      await tester.tap(find.byKey(ValueKey('amb-import-to-$file')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('amb-target-$target')));
      await tester.pumpAndSettle();
    }

    screenTest('fills the matching sounds and makes the rest your own', (tester) async {
      await open(tester);
      await tap(tester, 'amb-import');
      expect(find.text('Import 3 sounds'), findsOneWidget);
      expect(find.text('notes.txt'), findsNothing);
      await tap(tester, 'amb-import-go');
      expect(c.state.sound('rain')!.available, isTrue);
      expect(c.state.sound('campfire')!.available, isTrue);
      expect(c.state.sounds.last.name, 'Peaceful Lake');
      expect(engine.voices, isEmpty, reason: 'importing plays nothing');
      expect(find.textContaining('Added 3 sounds'), findsOneWidget);
    });

    screenTest('a file can be sent elsewhere or left out; a sound takes one file', (tester) async {
      await open(tester);
      await tap(tester, 'amb-import');
      await choose(tester, 'Peaceful Lake.mp3', 'rain');
      await choose(tester, 'Campfire.mp3', '+skip');
      expect(find.text('Import 2 sounds'), findsOneWidget);
      await tap(tester, 'amb-import-go');
      expect(c.state.sound('campfire')!.available, isFalse);
      expect(c.state.sound('rain')!.available, isTrue);
      expect(c.state.sounds.last.name, 'Rain', reason: 'the file that had Rain became a new sound');
    });

    screenTest('says which would replace a file, and Cancel changes nothing', (tester) async {
      await open(tester);
      await c.addFile('rain', '/old/rain.mp3');
      await tester.pump();
      await tap(tester, 'amb-import');
      expect(find.text('Replaces the file it has now'), findsOneWidget);
      await tap(tester, 'amb-import-cancel');
      expect(c.state.sound('campfire')!.available, isFalse);
    });

    screenTest('a folder with no sound files says so; choosing none does nothing', (tester) async {
      folder = ['/f/song.m4a'];
      await open(tester);
      await tap(tester, 'amb-import');
      expect(find.textContaining('No MP3, OGG, WAV or FLAC files'), findsOneWidget);
      folder = null;
      await tap(tester, 'amb-import');
      expect(find.byKey(const Key('amb-import-go')), findsNothing);
    });

    screenTest('environments get their own group, above My sounds, and can be deleted', (tester) async {
      folder = ['/f/water_env_swamp.mp3', '/f/Music Box.mp3'];
      await open(tester);
      expect(find.byKey(const ValueKey('amb-group-$ambienceEnvironmentCategory')), findsNothing);
      await tap(tester, 'amb-import');
      expect(find.text('Environment "Swamp"'), findsOneWidget);
      await tap(tester, 'amb-import-go');
      expect(find.byKey(const ValueKey('amb-group-$ambienceEnvironmentCategory')), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const ValueKey('amb-group-$ambienceEnvironmentCategory'))).dy,
          lessThan(tester.getTopLeft(find.byKey(const ValueKey('amb-group-$ambienceOwnCategory'))).dy));
      final swamp = c.state.sounds.firstWhere((s) => s.name == 'Swamp');
      expect(swamp.category, ambienceEnvironmentCategory);
      final again = AmbienceController(engine: engine, files: FakeFiles(), store: c.store);
      await again.load();
      expect(again.state.sound(swamp.id)!.category, ambienceEnvironmentCategory);
      again.dispose();
      await tester.longPress(find.byKey(ValueKey('amb-sound-${swamp.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Delete this sound'), findsOneWidget);
      await tap(tester, 'amb-remove');
      expect(find.byKey(const ValueKey('amb-group-$ambienceEnvironmentCategory')), findsNothing);
    });

    screenTest('is not offered from the other phone', (tester) async {
      await open(tester, owned: false);
      expect(find.byKey(const Key('amb-import')), findsNothing);
    });
  });

  group('the watched folder', () {
    setUp(() => folder = ['/f/Whale.mp3']);

    Future<void> importOnce(WidgetTester tester) async {
      await open(tester);
      await tap(tester, 'amb-import');
      await tap(tester, 'amb-import-go');
    }

    screenTest('is remembered after an import, and new matching files connect on coming back', (tester) async {
      await importOnce(tester);
      expect(c.watchedFolder, '/f');
      await tap(tester, 'amb-info');
      expect(find.textContaining('New files in "f"'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      inFolder = ['/f/Whale.mp3', '/f/Dolphins.mp3', '/f/random take.mp3'];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(c.state.sound('dolphins')!.available, isTrue);
      expect(find.textContaining('Added from your folder: Dolphins'), findsOneWidget);
      expect(c.state.sounds.where((s) => s.name == 'random take'), isEmpty);
      expect(engine.voices, isEmpty, reason: 'connecting plays nothing');
    });

    screenTest('connects when the screen opens', (tester) async {
      await c.setWatchedFolder('/f');
      inFolder = ['/f/Harp.mp3'];
      await open(tester);
      await tester.pumpAndSettle();
      expect(c.state.sound('harp')!.available, isTrue);
    });

    screenTest('a file taken away is not put back, until the folder is chosen again', (tester) async {
      await importOnce(tester);
      inFolder = ['/f/Whale.mp3'];
      await c.removeFile('whale');
      await tester.pumpAndSettle();
      await tap(tester, 'amb-check');
      expect(c.state.sound('whale')!.available, isFalse);
      expect(find.textContaining('No new files'), findsOneWidget);
      await tap(tester, 'amb-import');
      await tap(tester, 'amb-import-go');
      expect(c.state.sound('whale')!.available, isTrue);
    });

    screenTest('Import and Rescan are in the settings; Rescan with no folder says what to do', (tester) async {
      await open(tester);
      expect(find.text('Import a folder'), findsNothing);
      expect(find.byKey(const Key('amb-info')), findsNothing, reason: 'nothing watched');
      await openAmbienceSettings(tester);
      expect(find.text('Import a folder'), findsOneWidget);
      expect(find.byKey(const Key('amb-unwatch')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('amb-check')));
      await tester.tap(find.byKey(const Key('amb-check')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Import a folder first'), findsOneWidget);
    });

    screenTest('can be let go', (tester) async {
      await importOnce(tester);
      await tap(tester, 'amb-unwatch');
      expect(c.watchedFolder, isNull);
      expect(find.byKey(const Key('amb-info')), findsNothing);
    });
  });

  group('the Selected page', () {
    screenTest('shows only what is on, with the volumes, and empties as sounds are switched off', (tester) async {
      await open(tester);
      await category(tester, 'selected');
      expect(find.textContaining('Nothing is switched on'), findsOneWidget);
      await category(tester, 'ready');
      await sound(tester, 'pink-noise');
      await sound(tester, 'blue-noise');
      expect(tester.widget<Text>(find.byKey(const Key('amb-selected-count'))).data, '2');
      await tap(tester, 'amb-selected');
      expect(title(tester), 'Selected (2)');
      expect(find.byKey(const ValueKey('amb-sound-pink-noise')), findsOneWidget);
      expect(find.byKey(const ValueKey('amb-volume-blue-noise')), findsOneWidget);
      expect(find.byKey(const ValueKey('amb-sound-white-noise')), findsNothing);
      await sound(tester, 'pink-noise');
      expect(find.byKey(const ValueKey('amb-sound-pink-noise')), findsNothing);
      expect(title(tester), 'Selected (1)');
    });
  });

  screenTest('a sound can be made louder from its menu', (tester) async {
    await open(tester);
    await sound(tester, 'white-noise');
    final before = engine.voices['white-noise']!;
    await tester.longPress(find.byKey(const ValueKey('amb-sound-white-noise')));
    await tester.pumpAndSettle();
    await tap(tester, 'amb-boost');
    await tester.drag(find.byKey(const Key('amb-boost-slider')), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('amb-boost-value'))).data, '400%');
    await tap(tester, 'amb-boost-save');
    expect(engine.voices['white-noise'], closeTo(before * 4, 0.001));
  });

  group('icons', () {
    Future<void> hold(WidgetTester tester, String id) async {
      await tester.longPress(find.byKey(ValueKey('amb-sound-$id')));
      await tester.pumpAndSettle();
    }

    Finder onTile(String id, IconData icon) => find.descendant(of: find.byKey(ValueKey('amb-sound-$id')), matching: find.byIcon(icon));

    screenTest('a sound of your own can be given any icon, and it is remembered', (tester) async {
      await open(tester);
      await c.addOwnSound('Box', '/d/box.wav');
      await tester.pumpAndSettle();
      final id = c.state.sounds.last.id;
      Finder usual() => find.descendant(
          of: find.byKey(ValueKey('amb-sound-$id')),
          matching: find.byWidgetPredicate((w) => w is AmbiencePicture && w.name == 'game:musical-notes'));
      expect(usual(), findsOneWidget);
      expect(find.text('Hold a sound to change its picture.'), findsNothing, reason: 'no hint is needed');
      await hold(tester, id);
      await tap(tester, 'amb-icon');
      await tap(tester, 'amb-icon-tab-icons');
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'toy');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-icon-toy')));
      await tester.pumpAndSettle();
      expect(onTile(id, Icons.toys_rounded), findsOneWidget);
      final again = AmbienceController(engine: engine, files: FakeFiles(), store: c.store);
      await again.load();
      expect(again.state.sound(id)!.icon, 'toy');
      expect(AmbienceState.fromJson(again.state.toJson()).sound(id)!.icon, 'toy', reason: 'the other phone sees it');
      again.dispose();
      await hold(tester, id);
      await tap(tester, 'amb-icon');
      await tap(tester, 'amb-icon-usual');
      expect(usual(), findsOneWidget);
    });

    screenTest('an emoji can be found by a word and used', (tester) async {
      await open(tester);
      await hold(tester, 'white-noise');
      await tap(tester, 'amb-icon');
      await tap(tester, 'amb-icon-tab-emoji');
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'frog');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-icon-emoji:🐸')));
      await tester.pumpAndSettle();
      expect(c.state.sound('white-noise')!.icon, 'emoji:🐸');
      expect(find.descendant(of: find.byKey(const ValueKey('amb-sound-white-noise')), matching: find.text('🐸')), findsOneWidget);
    });

    screenTest('any emoji typed into the search can be used; nonsense finds nothing', (tester) async {
      await open(tester);
      await hold(tester, 'white-noise');
      await tap(tester, 'amb-icon');
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'qqqq');
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing found in Game-icons'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('amb-icon-search')), '🦥');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-icon-emoji:🦥')));
      await tester.pumpAndSettle();
      expect(c.state.sound('white-noise')!.icon, 'emoji:🦥');
    });

    screenTest('starts on Game-icons, searches only the chosen pack, and All searches every one', (tester) async {
      await open(tester);
      await hold(tester, 'white-noise');
      await tap(tester, 'amb-icon');
      Finder picture(String value) => find.byKey(ValueKey('amb-icon-$value'));
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'frog');
      await tester.pumpAndSettle();
      expect(picture('game:frog'), findsOneWidget);
      expect(picture('emoji:🐸'), findsNothing);
      await tap(tester, 'amb-icon-tab-phosphor');
      expect(find.textContaining('Nothing found in Phosphor'), findsOneWidget);
      await tap(tester, 'amb-icon-tab-all');
      expect(picture('game:frog'), findsOneWidget);
      expect(picture('emoji:🐸'), findsOneWidget);
      await tap(tester, 'amb-icon-tab-phosphor');
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'campfire');
      await tester.pumpAndSettle();
      await tester.tap(picture('ph:campfire'));
      await tester.pumpAndSettle();
      expect(c.state.sound('white-noise')!.icon, 'ph:campfire');
      expect(ambienceIconName(c.state.sound('white-noise')!), 'ph:campfire');
    });

    test('every pack picture has words and a drawing, and every sound of the app has one to start with', () {
      for (final (prefix, pack) in [(ambienceGamePrefix, ambienceGameIcons), (ambiencePhosphorPrefix, ambiencePhosphorIcons)]) {
        final all = [for (final g in pack.values) ...g];
        expect(all.length, greaterThan(120));
        for (final entry in all) {
          expect(entry.indexOf(' '), greaterThan(0), reason: entry);
          expect(ambiencePackArt, contains('$prefix${entry.split(' ').first}'));
        }
      }
      for (final usual in ambienceDefaultPictures.values) {
        expect(usual, startsWith(ambienceGamePrefix));
        expect(ambiencePackArt, contains(usual));
      }
    });

    testWidgets('every drawing can be drawn', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SingleChildScrollView(child: Wrap(children: [for (final name in ambiencePackArt.keys) AmbiencePicture(name, size: 8)])),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('every emoji entry has a picture and words, and there are plenty', () {
      final all = [for (final g in ambienceEmoji.values) ...g];
      expect(all.every((e) => e.indexOf(' ') > 0 && e.substring(e.indexOf(' ') + 1).trim().isNotEmpty), isTrue);
      expect(all.length, greaterThan(250));
      expect(ambienceIconLibrary.length, greaterThan(130));
    });

    screenTest('a built-in noise offers only the picture', (tester) async {
      await open(tester);
      await hold(tester, 'white-noise');
      expect(find.byKey(const Key('amb-icon')), findsOneWidget);
      expect(find.byKey(const Key('amb-replace')), findsNothing);
      expect(find.byKey(const Key('amb-remove')), findsNothing);
    });

    screenTest('the library fits a narrow phone', (tester) async {
      await open(tester, size: const Size(320, 600));
      await c.addFile('rain', '/d/rain.mp3');
      await tester.pumpAndSettle();
      await hold(tester, 'rain');
      await tap(tester, 'amb-icon');
      expect(tester.takeException(), isNull);
    });
  });

  screenTest('pinching and the menu change how many sounds are in a row, and it is remembered', (tester) async {
    await open(tester);
    Finder tile(String id) => find.byKey(ValueKey('amb-sound-$id'));
    int inRow() {
      final first = tester.getTopLeft(tile('white-noise')).dy;
      return ['white-noise', 'pink-noise', 'brown-noise', 'green-noise', 'blue-noise', 'gray-noise']
          .where((id) => tester.getTopLeft(tile(id)).dy == first)
          .length;
    }

    Future<void> pinch(double from, double to) async {
      final middle = tester.getCenter(find.byKey(const Key('amb-pages')));
      final a = await tester.startGesture(middle - Offset(from, 0), pointer: 11);
      final b = await tester.startGesture(middle + Offset(from, 0), pointer: 12);
      await a.moveTo(middle - Offset(to, 0));
      await b.moveTo(middle + Offset(to, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    }

    expect(inRow(), 3);
    await pinch(100, 60);
    expect(inRow(), 4);
    expect((await SharedPreferences.getInstance()).getInt('ambience_columns'), 4);
    await pinch(60, 100);
    expect(inRow(), 3);
    await inAmbienceSettings(tester, 'amb-columns');
    await tap(tester, 'amb-columns-2');
    await backFromAmbienceSettings(tester);
    expect(inRow(), 2);
    expect(tester.takeException(), isNull);
    // Another visit shows it the same way.
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await tester.pumpAndSettle();
    expect(inRow(), 2);
  });

  screenTest('a sound that is on is bordered, or solid white as chosen for emoji and for icons', (tester) async {
    await open(tester);
    await c.setIcon('pink-noise', 'emoji:🌸');
    await sound(tester, 'white-noise');
    await sound(tester, 'pink-noise');
    Material square(String id) => tester.widget<Material>(find
        .ancestor(
            of: find.descendant(of: find.byKey(ValueKey('amb-sound-$id')), matching: find.byType(AmbiencePicture)),
            matching: find.byType(Material))
        .first);
    bool solid(String id) => square(id).color == Colors.white;
    bool bordered(String id) => (square(id).shape! as RoundedRectangleBorder).side.width == 3;

    expect((solid('white-noise'), bordered('white-noise')), (false, true));
    expect((solid('pink-noise'), bordered('pink-noise')), (false, true));
    expect((solid('brown-noise'), bordered('brown-noise')), (false, false), reason: 'off');
    await inAmbienceSettings(tester, 'amb-look');
    await tap(tester, 'amb-look-icons-solid');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await backFromAmbienceSettings(tester);
    expect((solid('white-noise'), bordered('white-noise')), (true, false));
    expect((solid('pink-noise'), bordered('pink-noise')), (false, true), reason: 'emoji have their own choice');
    expect((await SharedPreferences.getInstance()).getBool('ambience_solid_icons'), isTrue);
    await inAmbienceSettings(tester, 'amb-look');
    await tap(tester, 'amb-look-emoji-solid');
    await tap(tester, 'amb-look-icons-bordered');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await backFromAmbienceSettings(tester);
    expect((solid('pink-noise'), solid('white-noise')), (true, false));
  });

  group('the Selected page, groups and clearing', () {
    screenTest('with nothing on, the animation is in the middle of the page', (tester) async {
      await open(tester);
      await category(tester, 'selected');
      final page = tester.getRect(find.byKey(const Key('amb-pages')));
      final block = tester.getCenter(find.byType(EmptyStateAnimation));
      expect(block.dx, closeTo(page.center.dx, 1));
      expect(block.dy, closeTo(page.center.dy, 1));
    });

    screenTest('the sounds have a button that switches them all off', (tester) async {
      await open(tester);
      await category(tester, 'selected');
      expect(find.byKey(const Key('empty-animation')), findsOneWidget, reason: 'nothing on: the resting animation');
      await category(tester, 'ready');
      await sound(tester, 'white-noise');
      await sound(tester, 'pink-noise');
      await category(tester, 'selected');
      expect(find.text('Sounds'), findsNothing, reason: 'the group needs no name');
      expect(find.text('Music'), findsNothing);
      expect(find.byKey(const Key('empty-animation')), findsNothing);
      await tester.tap(find.byKey(const Key('amb-clear-all')));
      await tester.pumpAndSettle();
      expect(c.state.active, isEmpty);
      expect(find.byKey(const Key('empty-animation')), findsOneWidget);
      expect(find.byKey(const Key('amb-clear-all')), findsNothing, reason: 'nothing left to clear');
    });
  });

  group('the banner while swiping', () {
    screenTest('two banners show between the pages, fading as the finger moves, and one when it settles', (tester) async {
      await open(tester);
      final inBanner = find.byKey(const Key('amb-banner'));
      Finder name(String text) => find.descendant(of: inBanner, matching: find.text(text));
      expect(name('Ready'), findsOneWidget);
      expect(name('Selected'), findsNothing);
      final drag = await tester.startGesture(tester.getCenter(find.byKey(const Key('amb-pages'))));
      for (var i = 0; i < 5; i++) {
        await drag.moveBy(const Offset(-80, 0));
        await tester.pump();
      }
      expect(name('Ready'), findsOneWidget);
      expect(name('Selected'), findsOneWidget, reason: 'the next banner is fading in');
      final fading = find.descendant(of: inBanner, matching: find.byType(Opacity)).evaluate().map((e) => (e.widget as Opacity).opacity);
      expect(fading.any((o) => o > 0 && o < 1), isTrue);
      await drag.up();
      await tester.pumpAndSettle();
      expect(name('Selected'), findsOneWidget);
      expect(name('Ready'), findsNothing, reason: 'settled: only the page it stopped on');
      expect(tester.takeException(), isNull);
    });
  });

  group('fireflies', () {
    Finder flies(String id) => find.descendant(of: find.byKey(ValueKey('amb-sound-$id')), matching: find.byType(Fireflies));

    screenTest('two fireflies sit on the sounds you added, and not on the ones that come with the app', (tester) async {
      await open(tester);
      await c.addOwnSound('Box', '/d/box.wav');
      await tester.pumpAndSettle();
      final own = c.state.sounds.last.id;
      expect(flies(own), findsOneWidget);
      await category(tester, 'ready');
      expect(find.byType(Fireflies), findsWidgets, reason: 'on the Ready page too');
      expect(flies('white-noise'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    screenTest('they are lively while sounds play and low when everything is off, but shown either way', (tester) async {
      await open(tester);
      await c.addOwnSound('Box', '/d/box.wav');
      await tester.pumpAndSettle();
      final own = c.state.sounds.last.id;
      double energy() => tester.widget<Fireflies>(flies(own)).energy;
      expect(energy(), closeTo(0.3, 0.001), reason: 'nothing on: low, not gone');
      await c.setActive(own, true);
      await c.play();
      await tester.pumpAndSettle();
      expect(energy(), 1.0);
      await c.pause();
      await tester.pumpAndSettle();
      expect(energy(), closeTo(0.3, 0.001));
      expect(flies(own), findsOneWidget);
    });

    screenTest('the menu sets their size and brightness, and turns them off', (tester) async {
      await open(tester);
      await c.addOwnSound('Box', '/d/box.wav');
      await tester.pumpAndSettle();
      final own = c.state.sounds.last.id;
      expect(tester.widget<Fireflies>(flies(own)).look.size, 1);
      await inAmbienceSettings(tester, 'amb-fireflies');
      await tester.drag(find.byKey(const Key('amb-fireflies-size')), const Offset(300, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const Key('amb-fireflies-light')), const Offset(-300, 0));
      await tester.pumpAndSettle();
      final kept = await SharedPreferences.getInstance();
      expect(kept.getDouble('ambience_firefly_size'), FireflyLook.maxSize);
      expect(kept.getDouble('ambience_firefly_light'), FireflyLook.minBrightness);
      await tester.tap(find.byKey(const Key('amb-fireflies-on')));
      await tester.pumpAndSettle();
      expect(kept.getBool('ambience_fireflies'), isFalse);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      // The window says how they are set now.
      expect(find.text('Off'), findsWidgets);
      await backFromAmbienceSettings(tester);
      expect(flies(own), findsNothing);
    });

    testWidgets('they drift while the app moves them, and hold still when it asks for no animation', (tester) async {
      FireflyClock.motion = true;
      addTearDown(() => FireflyClock.motion = false);
      Future<void> show({bool still = false}) => tester.pumpWidget(MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: const Scaffold(body: Center(child: Fireflies(side: 68, look: FireflyLook()))),
            ),
          ));
      await show();
      final moving = tester.binding.hasScheduledFrame;
      await tester.pump(const Duration(milliseconds: 300));
      expect(moving || tester.binding.hasScheduledFrame, isTrue, reason: 'asks for frames while shown');
      await show(still: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'still: no frames asked for');
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  group('the look of the tiles', () {
    screenTest('a sound that is on glows, and a tile shrinks a little while it is pressed', (tester) async {
      await open(tester);
      BoxDecoration glow(String id) => tester
          .widget<AnimatedContainer>(find
              .descendant(of: find.byKey(ValueKey('amb-sound-$id')), matching: find.byType(AnimatedContainer))
              .first)
          .decoration! as BoxDecoration;
      expect(glow('white-noise').boxShadow ?? const [], isEmpty);
      await sound(tester, 'white-noise');
      expect(glow('white-noise').boxShadow, isNotEmpty);
      expect(glow('pink-noise').boxShadow ?? const [], isEmpty, reason: 'only the one that is on');

      double scale() => tester
          .widget<AnimatedScale>(find.descendant(of: find.byKey(const ValueKey('amb-sound-pink-noise')), matching: find.byType(AnimatedScale)))
          .scale;
      expect(scale(), 1);
      final press = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('amb-sound-pink-noise'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), lessThan(1));
      await press.up();
      await tester.pumpAndSettle();
      expect(scale(), 1);
    });

    screenTest('each mix shows a strip of pictures of its sounds, in their groups\' colours', (tester) async {
      await open(tester);
      await tap(tester, 'amb-mixes');
      final strip = find.byKey(const ValueKey('amb-mix-strip-sleep'));
      expect(strip, findsOneWidget);
      final mix = ambiencePresets.firstWhere((m) => m.id == 'sleep');
      expect(find.descendant(of: strip, matching: find.byType(AmbiencePicture)), findsNWidgets(mix.layers.length.clamp(1, 4)));
      expect(tester.takeException(), isNull);
    });

    screenTest('the group name sits on a frosted pill, so it stays sharp over a picture', (tester) async {
      await open(tester);
      expect(find.descendant(of: find.byKey(const Key('amb-banner')), matching: find.byType(BackdropFilter)), findsWidgets);
      expect(find.byKey(const Key('amb-title-text')), findsOneWidget);
    });
  });

  group('searching', () {
    Future<void> type(WidgetTester tester, String words) async {
      await tester.enterText(find.byKey(const Key('amb-search-field')), words);
      await tester.pumpAndSettle();
    }

    Finder tile(String id) => find.byKey(ValueKey('amb-sound-$id'));
    String note(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('amb-search-note'))).data!;

    screenTest('finds sounds by their name or their group, empty places too, and switches them on', (tester) async {
      await open(tester);
      await tap(tester, 'amb-search');
      expect(note(tester), contains('Type the name'));
      expect(find.byKey(const Key('amb-title')), findsNothing, reason: 'the results replace the pages');
      await type(tester, 'NOISE');
      expect(tile('white-noise'), findsOneWidget);
      expect(tile('brown-noise'), findsOneWidget);
      await sound(tester, 'white-noise');
      expect(c.state.active.keys, ['white-noise']);
      await type(tester, 'noise pink');
      expect(tile('pink-noise'), findsOneWidget);
      expect(tile('white-noise'), findsNothing);
      // A whole group, by its name.
      final empty = c.state.sounds.firstWhere((s) => !s.available);
      await type(tester, c.state.categoryName(empty.category));
      expect(tile(empty.id), findsOneWidget, reason: 'one that still needs a file');
      expect(find.byKey(ValueKey('amb-found-${empty.category}')), findsOneWidget);
      await type(tester, 'qqqq');
      expect(note(tester), 'No sound matches "qqqq".');
    });

    screenTest('closing returns to the page left, by the X or the Back button', (tester) async {
      await open(tester);
      final group = c.state.sound('white-noise')!.category;
      await category(tester, group);
      final left = title(tester);
      await tap(tester, 'amb-search');
      await type(tester, 'rain');
      await tap(tester, 'amb-search-close');
      expect(title(tester), left);
      expect(tile('white-noise'), findsOneWidget);
      await tap(tester, 'amb-search');
      expect(note(tester), contains('Type the name'), reason: 'starts empty again');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-search-field')), findsNothing);
      expect(title(tester), left);
    });

    screenTest('the buttons below leave the search; they hide while the keyboard is up', (tester) async {
      await open(tester, size: const Size(360, 700), bare: true);
      await tap(tester, 'amb-search');
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('amb-master')), findsNothing);
      await type(tester, 'noise');
      expect(tile('white-noise'), findsOneWidget);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await tap(tester, 'amb-home');
      expect(find.byKey(const Key('amb-search-field')), findsNothing);
      expect(title(tester), 'Ready');
    });

    screenTest('works from the other phone', (tester) async {
      await open(tester, owned: false);
      await tap(tester, 'amb-search');
      await type(tester, 'pink');
      expect(tile('pink-noise'), findsOneWidget);
    });
  });

  screenTest('every picture of both packs can be searched, chosen and drawn', (tester) async {
    final every = ambienceEveryArt.value!;
    expect(every.keys.where((k) => k.startsWith(ambienceGamePrefix)).length, greaterThan(3500));
    expect(every.keys.where((k) => k.startsWith(ambiencePhosphorPrefix)).length, greaterThan(1200));
    // The chosen ones are the same drawings as in the packs.
    expect(ambiencePackArt.entries.where((e) => every[e.key] != e.value), isEmpty);
    final other = every.keys.firstWhere((k) => k.startsWith(ambienceGamePrefix) && !ambiencePackArt.containsKey(k));
    final label = other.substring(ambienceGamePrefix.length).replaceAll('-', ' ');

    await open(tester);
    await tester.longPress(find.byKey(const ValueKey('amb-sound-white-noise')));
    await tester.pumpAndSettle();
    await tap(tester, 'amb-icon');
    await tester.enterText(find.byKey(const Key('amb-icon-search')), label);
    await tester.pumpAndSettle();
    expect(find.text('More from Game-icons'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('amb-icon-$other')));
    await tester.pumpAndSettle();
    expect(c.state.sound('white-noise')!.icon, other);
    expect(ambienceIconName(c.state.sound('white-noise')!), other);
    expect(
        find.descendant(of: find.byKey(const ValueKey('amb-sound-white-noise')), matching: find.byType(SvgPicture)),
        findsOneWidget);
    // A name no pack has shows the note instead of nothing.
    await c.setIcon('white-noise', 'game:no-such-picture');
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('amb-sound-white-noise')), matching: find.byIcon(Icons.music_note_rounded)),
        findsOneWidget);
  });

  screenTest('five in a row fits a narrow phone', (tester) async {
    SharedPreferences.setMockInitialValues({'ambience_columns': 5});
    await open(tester, size: const Size(320, 700));
    await tester.pumpAndSettle();
    await sound(tester, 'white-noise');
    expect(tester.takeException(), isNull);
  });

  screenTest('Ready shows what can be played; a category shows all its places', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('amb-sound-white-noise')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-sound-gray-noise')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-sound-rain')), findsNothing, reason: 'no file yet');
    expect(find.byKey(const Key('amb-add-own')), findsOneWidget);
    expect(status(tester), 'Tap a sound to begin');
    expect(tester.widget<IconButton>(find.byKey(const Key('amb-play'))).onPressed, isNull);
    await category(tester, 'Rain');
    expect(find.byKey(const ValueKey('amb-add-rain')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-sound-umbrella')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-sound-white-noise')), findsNothing);
    await c.addFile('umbrella', '/d/u.mp3');
    await tester.pumpAndSettle();
    await category(tester, 'ready');
    expect(find.byKey(const ValueKey('amb-sound-umbrella')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-group-Rain')), findsOneWidget);
  });

  screenTest('swiping goes from page to page, and the title follows', (tester) async {
    await open(tester);
    Future<void> swipe(double by) async {
      await tester.fling(find.byKey(const Key('amb-pages')), Offset(by, 0), 1000);
      await tester.pumpAndSettle();
    }

    expect(title(tester), 'Ready');
    await swipe(-300);
    expect(title(tester), 'Selected');
    await swipe(-300);
    expect(title(tester), 'Rain');
    expect(find.byKey(const ValueKey('amb-sound-umbrella')), findsOneWidget);
    await swipe(-300);
    expect(title(tester), 'Ocean');
    expect(find.byKey(const ValueKey('amb-sound-whale')), findsOneWidget);
    await swipe(300);
    expect(title(tester), 'Rain');
    await tap(tester, 'amb-home');
    expect(title(tester), 'Ready');
    await tap(tester, 'amb-groups');
    expect(find.byKey(const ValueKey('amb-cat-Zen Garden')), findsOneWidget);
  });

  screenTest('a new group appearing does not move you off the one you are on', (tester) async {
    await open(tester);
    await category(tester, ambienceOwnCategory);
    await c.addOwnSound('Swamp', '/d/s.mp3', environment: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('amb-group-$ambienceOwnCategory')), findsOneWidget);
    expect(find.byKey(const ValueKey('amb-group-$ambienceEnvironmentCategory')), findsNothing);
  });

  screenTest('a tap switches a sound on, with its volume slider; again switches it off', (tester) async {
    await open(tester);
    await sound(tester, 'white-noise');
    await sound(tester, 'brown-noise');
    expect(engine.voices.keys, {'white-noise', 'brown-noise'});
    expect(status(tester), '2 sounds on');
    expect(find.byKey(const ValueKey('amb-volume-white-noise')), findsOneWidget);
    final before = engine.voices['white-noise']!;
    await tester.drag(find.byKey(const ValueKey('amb-volume-white-noise')), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(engine.voices['white-noise']!, greaterThan(before));
    await sound(tester, 'white-noise');
    expect(find.byKey(const ValueKey('amb-volume-white-noise')), findsNothing);
    expect(engine.voices.keys, {'brown-noise'});
  });

  screenTest('tapping a sound with no file picks one, and it plays', (tester) async {
    await open(tester);
    await category(tester, 'Rain');
    await sound(tester, 'rain');
    expect(engine.paths['rain'], '/kept/rain.mp3');
    expect(find.byKey(const ValueKey('amb-add-rain')), findsNothing);
  });

  screenTest('a file of the wrong kind is explained', (tester) async {
    picked = '/down/rain.m4a';
    await open(tester);
    await category(tester, 'Rain');
    await sound(tester, 'rain');
    expect(find.textContaining('MP3, OGG, WAV or FLAC'), findsOneWidget);
    expect(engine.voices, isEmpty);
  });

  screenTest('a sound of your own is added with a name, and deleted by holding it', (tester) async {
    picked = '/down/music box.wav';
    await open(tester);
    await tap(tester, 'amb-add-own');
    expect(tester.widget<TextField>(find.byKey(const Key('amb-name'))).controller!.text, 'music box');
    await tap(tester, 'amb-name-save');
    expect(find.text('music box'), findsOneWidget);
    final id = c.state.sounds.last.id;
    await tester.longPress(find.byKey(ValueKey('amb-sound-$id')));
    await tester.pumpAndSettle();
    await tap(tester, 'amb-remove');
    expect(find.text('music box'), findsNothing);
  });

  screenTest('pause, play and stop', (tester) async {
    await open(tester);
    await sound(tester, 'pink-noise');
    await tap(tester, 'amb-play');
    expect(engine.paused, isTrue);
    await tap(tester, 'amb-play');
    expect(engine.paused, isFalse);
    await tap(tester, 'amb-stop');
    expect(engine.voices, isEmpty);
    await tap(tester, 'amb-play');
    expect(engine.voices.keys, {'pink-noise'});
  });

  screenTest('the sleep timer shows what is left', (tester) async {
    await open(tester);
    await sound(tester, 'pink-noise');
    await tap(tester, 'amb-timer');
    await tap(tester, 'amb-timer-45');
    expect(status(tester), contains('45:00 left'));
    await tap(tester, 'amb-timer');
    await tap(tester, 'amb-timer-0');
    expect(status(tester), isNot(contains('left')));
  });

  screenTest('a mix is saved, found, played and deleted', (tester) async {
    await open(tester);
    await sound(tester, 'pink-noise');
    await sound(tester, 'brown-noise');
    await tap(tester, 'amb-mixes');
    await tap(tester, 'amb-mix-save');
    await tester.enterText(find.byKey(const Key('amb-name')), 'Pampatulog');
    await tap(tester, 'amb-name-save');
    expect(status(tester), 'Pampatulog · 2 sounds');
    await sound(tester, 'brown-noise');
    final id = c.state.mixes.last.id;
    await tap(tester, 'amb-mixes');
    await tester.tap(find.byKey(ValueKey('amb-mix-$id')));
    await tester.pumpAndSettle();
    expect(engine.voices.keys, {'pink-noise', 'brown-noise'});
    await tap(tester, 'amb-mixes');
    await tester.tap(find.byKey(ValueKey('amb-mix-delete-$id')));
    await tester.pumpAndSettle();
    expect(c.state.mixes, hasLength(ambiencePresets.length));
  });

  screenTest('a ready-made mix says what it plays without', (tester) async {
    await open(tester);
    await tap(tester, 'amb-mixes');
    await tester.tap(find.byKey(const ValueKey('amb-mix-sleep')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Playing without Morning Rain'), findsOneWidget);
    expect(engine.voices.keys, {'white-noise'});
  });

  screenTest('ready-made mixes that can play come first, and the others say what they need', (tester) async {
    await open(tester);
    await tap(tester, 'amb-mixes');
    final playable = tester.getTopLeft(find.byKey(const ValueKey('amb-mix-calm-noise'))).dy;
    final waiting = tester.getTopLeft(find.byKey(const ValueKey('amb-mix-campfire'))).dy;
    expect(playable, lessThan(waiting));
    expect(find.text('A crackling fire in a light breeze.'), findsOneWidget);
    expect(find.textContaining('Needs: Campfire'), findsWidgets);
  });

  screenTest('the maximum volume stops the volume slider there', (tester) async {
    await open(tester);
    await sound(tester, 'white-noise');
    await c.setMaxVolume(0.3);
    await tester.pump();
    await tester.drag(find.byKey(const Key('amb-master')), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(c.state.master, closeTo(0.3, 0.001));
    await tap(tester, 'amb-max');
    await tester.drag(find.byKey(const Key('amb-max-slider')), const Offset(400, 0));
    await tap(tester, 'amb-max-save');
    expect(c.state.maxVolume, closeTo(1, 0.001));
  });

  screenTest('from the other phone: no files, and it says where to add them', (tester) async {
    await open(tester, owned: false);
    expect(find.byKey(const Key('amb-max')), findsOneWidget, reason: 'the loudest allowed can be set from there');
    expect(find.byKey(const Key('amb-add-own')), findsNothing);
    await category(tester, 'Rain');
    await sound(tester, 'rain');
    expect(find.textContaining('on the phone that plays'), findsOneWidget);
    await category(tester, 'ready');
    await sound(tester, 'white-noise');
    expect(engine.voices.keys, {'white-noise'});
  });

  screenTest('nothing can be done while reconnecting', (tester) async {
    await open(tester, enabled: false);
    await sound(tester, 'white-noise');
    expect(engine.voices, isEmpty);
  });

  screenTest('fits a narrow phone', (tester) async {
    await open(tester, size: const Size(320, 600));
    await c.setActive('white-noise', true);
    await c.setTimer(120);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
