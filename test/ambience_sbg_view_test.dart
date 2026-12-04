import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_icons.dart';
import 'package:remote_tunes/features/ambience/ambience_sbg.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

String session(String name, int minutes) => '''
## $name
## $minutes Minutes
a: pink/30 300+10/20
q: -
NOW a
+00:${minutes.toString().padLeft(2, '0')}:00 q
''';

void main() {
  late FakeEngine engine;
  late FakeFiles files;
  late AmbienceController c;
  List<SbgSource>? picked;
  var pickedFolder = <bool>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAmbienceIcons();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({"ambience_sbg_view": "list"});
    engine = FakeEngine();
    files = FakeFiles();
    c = AmbienceController(engine: engine, files: files, store: MemoryAmbienceStore());
    picked = null;
    pickedFolder = [];
  });

  AmbienceOwner owner() => AmbienceOwner(
        pickFile: () async => null,
        addFile: c.addFile,
        addOwnSound: c.addOwnSound,
        removeFile: c.removeFile,
        setMaxVolume: c.setMaxVolume,
        pickSbg: (folder) async {
          pickedFolder.add(folder);
          return picked;
        },
        importSbg: c.importSbg,
        deleteSbg: c.deleteSbg,
        arrangeSbg: c.arrangeSbg,
        sbgNotes: c.sbgNotes,
        setIcon: c.setIcon,
      );

  Future<void> fill() async {
    await c.load();
    for (final (path, name, mins) in [('/a', 'Alpha', 20), ('/b', 'Bravo', 30), ('/c', 'Charlie', 15), ('/d', 'Delta', 45)]) {
      files.sources[path] = Uint8List.fromList(utf8.encode(session(name, mins)));
    }
    await c.importSbg([
      (path: '/a', group: 'Sleep', strength: 'Strong'),
      (path: '/b', group: 'Sleep', strength: 'Moderate'),
      (path: '/c', group: 'Focus', strength: 'Strong'),
      (path: '/d', group: 'Focus', strength: 'Very Strong'),
    ]);
  }

  Future<void> open(WidgetTester tester, {bool owned = true}) async {
    tester.view.physicalSize = const Size(420, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await c.load();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c, owner: owned ? owner() : null))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('amb-title')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('amb-cat-SBG sessions')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('amb-cat-SBG sessions')));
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

  /// Opens the three dots at the top and chooses one of what is in it.
  Future<void> dragBy(WidgetTester tester, Key key, double dy) async {
    final g = await tester.startGesture(tester.getCenter(find.byKey(key)));
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(Offset(0, dy / 8));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  Future<void> fromMenu(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(const Key('sbg-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  String idOf(String name) => c.state.sbg.firstWhere((s) => s.name == name).id;

  Future<void> openGroup(WidgetTester tester, String group) async {
    await tester.ensureVisible(find.byKey(Key('sbg-group-$group')));
    await tester.tap(find.byKey(Key('sbg-group-$group')));
    await tester.pumpAndSettle();
  }

  group('the page', () {
    screenTest('with sessions listed, importing and deleting are in a three-dots menu and the note is small', (tester) async {
      await fill();
      await open(tester);
      expect(find.byKey(const Key('sbg-import-folder')), findsNothing, reason: 'no big buttons over the list');
      expect(find.byKey(const Key('sbg-delete-all')), findsNothing);
      expect(find.byKey(const Key('sbg-menu')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('sbg-intro'))).style!.fontSize, lessThanOrEqualTo(12));
      expect(text(tester, 'sbg-intro').length, lessThan(70), reason: 'a short note');
      await tester.tap(find.byKey(const Key('sbg-menu')));
      await tester.pumpAndSettle();
      for (final k in ['sbg-import-folder', 'sbg-import-files', 'sbg-delete-all']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Import a folder'), findsOneWidget);
      expect(find.text('Import files'), findsOneWidget);
      expect(find.text('Delete all'), findsOneWidget);
    });

    screenTest('with nothing listed the two ways to import are small buttons in plain sight, and there is no menu', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('sbg-menu')), findsNothing);
      expect(tester.getSize(find.byKey(const Key('sbg-import-folder'))).height, lessThanOrEqualTo(34));
      expect(tester.getSize(find.byKey(const Key('sbg-import-files'))).height, lessThanOrEqualTo(34));
    });

    screenTest('with nothing imported it says how, and offers the two ways', (tester) async {
      await open(tester);
      expect(find.textContaining('No sessions yet. Import a folder'), findsOneWidget);
      expect(find.byKey(const Key('sbg-import-folder')), findsOneWidget);
      expect(find.byKey(const Key('sbg-import-files')), findsOneWidget);
      expect(find.byKey(const Key('sbg-search')), findsNothing);
    });

    screenTest('the importing is asked for, and what it did is said', (tester) async {
      await open(tester);
      files.sources['/ok'] = Uint8List.fromList(utf8.encode(session('Okay', 10)));
      files.sources['/bad'] = Uint8List.fromList(utf8.encode('nonsense'));
      picked = [(path: '/ok', group: 'Sleep', strength: 'Mild'), (path: '/bad', group: 'Sleep', strength: 'Mild')];
      await tester.tap(find.byKey(const Key('sbg-import-folder')));
      await tester.pumpAndSettle();
      expect(pickedFolder, [true]);
      expect(find.text('Imported 1 session'), findsOneWidget);
      expect(find.text('1 added.'), findsOneWidget);
      expect(find.textContaining('1 file could not be read'), findsOneWidget);
      expect(find.textContaining('bad: Cannot read the line'), findsOneWidget, reason: 'which file, and why');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(c.state.sbg.single.name, 'Okay');
      await fromMenu(tester, 'sbg-import-files');
      expect(pickedFolder, [true, false]);
      expect(find.text('Imported 1 session'), findsOneWidget, reason: 'the same again is an update');
      expect(find.text('1 updated (the same name in the same place).'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // Nothing picked: nothing happens.
      picked = null;
      await fromMenu(tester, 'sbg-import-files');
      expect(find.byKey(const Key('sbg-import-result')), findsNothing);
    });

    screenTest('sessions are in groups, with the milder first, and a count', (tester) async {
      await fill();
      await open(tester);
      expect(text(tester, 'sbg-count'), '4 sessions in 2 groups');
      expect(find.byKey(const Key('sbg-group-Focus')), findsOneWidget);
      expect(find.byKey(const Key('sbg-group-Sleep')), findsOneWidget);
      expect(find.byKey(Key('sbg-row-${idOf('Alpha')}')), findsNothing, reason: 'closed until opened');
      await openGroup(tester, 'Sleep');
      final bravo = tester.getTopLeft(find.byKey(Key('sbg-row-${idOf('Bravo')}'))).dy;
      final alpha = tester.getTopLeft(find.byKey(Key('sbg-row-${idOf('Alpha')}'))).dy;
      expect(bravo, lessThan(alpha), reason: 'Moderate comes before Strong');
      expect(text(tester, 'sbg-info-${idOf('Alpha')}'), '20 min · Strong · 1 step');
      await openGroup(tester, 'Focus');
      final delta = tester.getTopLeft(find.byKey(Key('sbg-row-${idOf('Delta')}'))).dy;
      final charlie = tester.getTopLeft(find.byKey(Key('sbg-row-${idOf('Charlie')}'))).dy;
      expect(charlie, lessThan(delta), reason: 'Strong before Very Strong');
    });

    screenTest('each session has a picture, that of its group to start with, and it can be changed from its menu', (tester) async {
      await fill();
      await open(tester);
      await openGroup(tester, 'Sleep');
      final id = idOf('Alpha');
      AmbiencePicture picture(String id) => tester.widget<AmbiencePicture>(find.byKey(Key('sbg-picture-$id')));
      expect(picture(id).name, sbgDefaultIcon('Sleep'));
      expect(picture(idOf('Bravo')).name, sbgDefaultIcon('Sleep'));
      await tester.tap(find.byKey(Key('sbg-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-icon-tab-icons')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'toy');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-icon-toy')));
      await tester.pumpAndSettle();
      expect(c.state.sound(id)!.icon, 'toy');
      expect(c.state.sound(idOf('Bravo'))!.icon, sbgDefaultIcon('Sleep'), reason: 'only that one');
      // The usual one comes back.
      await tester.tap(find.byKey(Key('sbg-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change the picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-icon-usual')));
      await tester.pumpAndSettle();
      expect(c.state.sound(id)!.icon, sbgDefaultIcon('Sleep'));
    });

    screenTest('one picture for a whole group', (tester) async {
      await fill();
      await open(tester);
      await tester.ensureVisible(find.byKey(const Key('sbg-group-picture-Sleep')));
      await tester.tap(find.byKey(const Key('sbg-group-picture-Sleep')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('amb-icon-tab-icons')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('amb-icon-search')), 'toy');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amb-icon-toy')));
      await tester.pumpAndSettle();
      expect([c.state.sound(idOf('Alpha'))!.icon, c.state.sound(idOf('Bravo'))!.icon], ['toy', 'toy']);
      expect(c.state.sound(idOf('Charlie'))!.icon, sbgDefaultIcon('Focus'), reason: 'the other group is not touched');
    });

    screenTest('the group that has a session playing is marked, also when it is closed, and so is the session', (tester) async {
      await fill();
      await open(tester);
      expect(find.byKey(const Key('sbg-group-playing-Sleep')), findsNothing);
      expect(text(tester, 'sbg-group-info-Sleep'), '2 sessions');
      await openGroup(tester, 'Sleep');
      await tester.tap(find.byKey(Key('sbg-play-${idOf('Alpha')}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sbg-playing')), findsOneWidget, reason: 'on the session');
      expect(find.descendant(of: find.byKey(Key('sbg-row-${idOf('Alpha')}')), matching: find.byKey(const Key('sbg-playing'))), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('sbg-row-${idOf('Bravo')}')), matching: find.byKey(const Key('sbg-playing'))), findsNothing);
      expect(find.byKey(const Key('sbg-group-playing-Sleep')), findsOneWidget);
      expect(find.byKey(const Key('sbg-group-playing-Focus')), findsNothing);
      expect(text(tester, 'sbg-group-info-Sleep'), '2 sessions · playing now');
      // Closed, the group still shows it.
      await openGroup(tester, 'Sleep');
      expect(find.byKey(Key('sbg-row-${idOf('Alpha')}')), findsNothing);
      expect(find.byKey(const Key('sbg-group-playing-Sleep')), findsOneWidget);
      // Another group: the marker moves.
      await openGroup(tester, 'Focus');
      await tester.tap(find.byKey(Key('sbg-play-${idOf('Charlie')}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sbg-group-playing-Sleep')), findsNothing);
      expect(find.byKey(const Key('sbg-group-playing-Focus')), findsOneWidget);
      await tester.tap(find.byKey(Key('sbg-stop-${idOf('Charlie')}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sbg-group-playing-Focus')), findsNothing);
      expect(find.byKey(const Key('sbg-playing')), findsNothing);
    });

    screenTest('the search finds by name, group or strength', (tester) async {
      await fill();
      await open(tester);
      await tester.enterText(find.byKey(const Key('sbg-search')), 'very');
      await tester.pumpAndSettle();
      expect(text(tester, 'sbg-count'), '1 found');
      expect(find.byKey(Key('sbg-row-${idOf('Delta')}')), findsOneWidget, reason: 'open while searching');
      await tester.enterText(find.byKey(const Key('sbg-search')), 'sleep strong');
      await tester.pumpAndSettle();
      expect(find.byKey(Key('sbg-row-${idOf('Alpha')}')), findsOneWidget);
      expect(find.byKey(Key('sbg-row-${idOf('Bravo')}')), findsNothing);
      await tester.enterText(find.byKey(const Key('sbg-search')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.textContaining('No session matches'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sbg-search-clear')));
      await tester.pumpAndSettle();
      expect(text(tester, 'sbg-count'), '4 sessions in 2 groups');
    });

    screenTest('Play starts it and shows how far; Stop ends it; only one at a time', (tester) async {
      await fill();
      await open(tester);
      await openGroup(tester, 'Sleep');
      await tester.tap(find.byKey(Key('sbg-play-${idOf('Alpha')}')));
      await tester.pumpAndSettle();
      expect(engine.voices.keys, [idOf('Alpha')]);
      engine.remaining = const Duration(minutes: 15);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(text(tester, 'sbg-left-${idOf('Alpha')}'), '15:00 left');
      expect(find.byKey(Key('sbg-progress-${idOf('Alpha')}')), findsOneWidget);
      await tester.tap(find.byKey(Key('sbg-play-${idOf('Bravo')}')));
      await tester.pumpAndSettle();
      expect(engine.voices.keys, [idOf('Bravo')]);
      expect(find.byKey(Key('sbg-play-${idOf('Alpha')}')), findsOneWidget, reason: 'the first is stopped');
      await tester.tap(find.byKey(Key('sbg-stop-${idOf('Bravo')}')));
      await tester.pumpAndSettle();
      expect(c.state.active, isEmpty);
    });

    screenTest('the menu: a short preview, what the file says, and delete', (tester) async {
      await fill();
      await open(tester);
      await openGroup(tester, 'Sleep');
      final id = idOf('Alpha');
      await tester.tap(find.byKey(Key('sbg-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview (a short version)'));
      await tester.pumpAndSettle();
      expect(engine.streams[id]!.totalSeconds, closeTo(sbgTrialSeconds, 1e-6));
      await tester.tap(find.byKey(Key('sbg-stop-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('sbg-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About this file'));
      await tester.pumpAndSettle();
      expect(find.text('What the file says about itself:'), findsOneWidget);
      expect(find.textContaining('20 Minutes'), findsOneWidget);
      // Wide (nearly the screen) and in a small type, so more is in view.
      expect(tester.getSize(find.byKey(const Key('sbg-notes'))).width, greaterThan(420 - 40));
      expect(tester.widget<Text>(find.byKey(const Key('sbg-notes-text'))).style!.fontSize, lessThanOrEqualTo(12));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('sbg-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('original files are not touched'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sbg-delete-yes')));
      await tester.pumpAndSettle();
      expect(c.state.sbg.map((s) => s.name), isNot(contains('Alpha')));
      expect(find.byKey(Key('sbg-row-$id')), findsNothing);
    });

    screenTest('the order can be changed: groups, and the sessions of a group; and set back to the automatic one', (tester) async {
      await fill();
      await open(tester);
      double top(String g) => tester.getTopLeft(find.byKey(Key('sbg-group-$g'))).dy;
      expect(top('Focus'), lessThan(top('Sleep')), reason: 'by name to begin with');
      await fromMenu(tester, 'sbg-arrange');
      expect(find.byKey(const Key('sbg-order-groups')), findsOneWidget);
      // Sleep up above Focus.
      await dragBy(tester, const Key('sbg-order-drag-Sleep'), -80);
      expect(c.state.sbgArranged, isTrue);
      expect(c.state.sbg.first.group, 'Sleep');
      // Its sessions: the second one first.
      await tester.tap(find.byKey(const ValueKey('sbg-order-group-Sleep')));
      await tester.pumpAndSettle();
      final first = c.state.sbg.first.id;
      await dragBy(tester, ValueKey('sbg-order-sdrag-${c.state.sbg[1].id}'), -70);
      expect(c.state.sbg.first.id, isNot(first));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(top('Sleep'), lessThan(top('Focus')), reason: 'the page follows the order');
      await fromMenu(tester, 'sbg-arrange-auto');
      expect(c.state.sbgArranged, isFalse);
      expect(top('Focus'), lessThan(top('Sleep')));
    });

    group('looking at them', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      screenTest('groups are cards that open a page of tiles; tap a tile to play, and back goes to the cards', (tester) async {
        await fill();
        await open(tester);
        expect(find.byKey(const Key('sbg-cards')), findsOneWidget);
        expect(find.byKey(const Key('sbg-card-Sleep')), findsOneWidget);
        expect(find.byKey(const Key('sbg-card-count-Sleep')), findsOneWidget);
        expect(find.byKey(Key('sbg-tile-${idOf('Alpha')}')), findsNothing, reason: 'closed');
        await tester.tap(find.byKey(const Key('sbg-card-Sleep')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('sbg-tile-${idOf('Alpha')}')), findsOneWidget);
        expect(find.byKey(Key('sbg-tile-${idOf('Charlie')}')), findsNothing, reason: 'another group');
        await tester.tap(find.byKey(Key('sbg-tile-${idOf('Alpha')}')));
        await tester.pumpAndSettle();
        expect(c.state.active.keys, contains(idOf('Alpha')));
        expect(find.byKey(const Key('sbg-group-playing-Sleep')), findsOneWidget);
        await tester.tap(find.byKey(Key('sbg-tile-${idOf('Alpha')}')));
        await tester.pumpAndSettle();
        expect(c.state.active, isEmpty);
        await tester.tap(find.byKey(const Key('sbg-back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sbg-cards')), findsOneWidget);
      });

      screenTest('a card shows a marker while one of its sessions plays, also when it is closed', (tester) async {
        await fill();
        await c.setActive(idOf('Charlie'), true);
        await open(tester);
        expect(find.byKey(const Key('sbg-card-Focus')), findsOneWidget);
        expect(find.descendant(of: find.byKey(const Key('sbg-card-Focus')), matching: find.byIcon(Icons.graphic_eq_rounded)), findsOneWidget);
        expect(find.descendant(of: find.byKey(const Key('sbg-card-Sleep')), matching: find.byIcon(Icons.graphic_eq_rounded)), findsNothing);
      });

      screenTest('the three views are chosen on the page and remembered; a search shows tiles under their groups', (tester) async {
        await fill();
        await open(tester);
        await tester.tap(find.byKey(const Key('sbg-view-tiles')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('sbg-tile-${idOf('Alpha')}')), findsOneWidget);
        expect(find.byKey(Key('sbg-tile-${idOf('Charlie')}')), findsOneWidget, reason: 'all of them, under their groups');
        expect((await SharedPreferences.getInstance()).getString('ambience_sbg_view'), 'tiles');
        await tester.tap(find.byKey(const Key('sbg-view-list')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('sbg-group-Sleep')), findsOneWidget);
        expect(find.byKey(Key('sbg-tile-${idOf('Alpha')}')), findsNothing);
        await tester.tap(find.byKey(const Key('sbg-view-cards')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('sbg-search')), 'bravo');
        await tester.pumpAndSettle();
        expect(find.byKey(Key('sbg-tile-${idOf('Bravo')}')), findsOneWidget);
        expect(find.byKey(Key('sbg-tile-${idOf('Alpha')}')), findsNothing);
      });

      screenTest('pinching changes how many tiles are in a row, the same as for the sounds', (tester) async {
        await fill();
        await open(tester);
        await tester.tap(find.byKey(const Key('sbg-view-tiles')));
        await tester.pumpAndSettle();
        int inRow() {
          final first = tester.getTopLeft(find.byKey(Key('sbg-tile-${idOf('Alpha')}'))).dy;
          return [for (final n in ['Alpha', 'Bravo', 'Charlie', 'Delta']) n]
              .where((n) => tester.getTopLeft(find.byKey(Key('sbg-tile-${idOf(n)}'))).dy == first)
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

        expect(inRow(), 2, reason: 'three across, two in the Sleep group and the first of Focus on the next line');
        await pinch(100, 60);
        expect(find.byKey(const Key('sbg-tiles')), findsWidgets);
        expect((await SharedPreferences.getInstance()).getInt('ambience_columns'), 4);
        final narrow = tester.getSize(find.byKey(Key('sbg-tile-${idOf('Alpha')}'))).width;
        await pinch(60, 100);
        expect((await SharedPreferences.getInstance()).getInt('ambience_columns'), 3);
        expect(tester.getSize(find.byKey(Key('sbg-tile-${idOf('Alpha')}'))).width, greaterThan(narrow));
      });

      screenTest('selecting: hold a tile, pick more, delete the picked after asking', (tester) async {
        await fill();
        await open(tester);
        await tester.tap(find.byKey(const Key('sbg-card-Sleep')));
        await tester.pumpAndSettle();
        await tester.longPress(find.byKey(Key('sbg-tile-${idOf('Alpha')}')));
        await tester.pumpAndSettle();
        expect(text(tester, 'sbg-selected-count'), '1 selected');
        await tester.tap(find.byKey(Key('sbg-tile-${idOf('Bravo')}')));
        await tester.pumpAndSettle();
        expect(text(tester, 'sbg-selected-count'), '2 selected');
        expect(c.state.active, isEmpty, reason: 'tapping while selecting does not play');
        await tester.tap(find.byKey(const Key('sbg-selected-delete')));
        await tester.pumpAndSettle();
        expect(find.text('Delete 2 selected sessions?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('sbg-delete-yes')));
        await tester.pumpAndSettle();
        expect(c.state.sbg.map((s) => s.name).toSet(), {'Charlie', 'Delta'});
        expect(find.byKey(const Key('sbg-selected-count')), findsNothing, reason: 'selecting is over');
      });

      screenTest('selecting a whole group from its card, All, and Done', (tester) async {
        await fill();
        await open(tester);
        await tester.longPress(find.byKey(const Key('sbg-card-Focus')));
        await tester.pumpAndSettle();
        expect(text(tester, 'sbg-selected-count'), '2 selected');
        await tester.tap(find.byKey(const Key('sbg-select-all')));
        await tester.pumpAndSettle();
        expect(text(tester, 'sbg-selected-count'), '4 selected');
        await tester.tap(find.byKey(const Key('sbg-select-done')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sbg-selected-count')), findsNothing);
        expect(c.state.sbg, hasLength(4));
      });
    });

    screenTest('Delete all takes every one away after asking', (tester) async {
      await fill();
      await open(tester);
      await fromMenu(tester, 'sbg-delete-all');
      expect(find.text('Delete all 4 imported sessions?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sbg-delete-yes')));
      await tester.pumpAndSettle();
      expect(c.state.sbg, isEmpty);
      expect(find.byKey(const Key('sbg-search')), findsNothing);
    });

    screenTest('Delete all asks first: Cancel keeps every session, and nothing is deleted until it is confirmed', (tester) async {
      await fill();
      await open(tester);
      await fromMenu(tester, 'sbg-delete-all');
      expect(find.text('Delete all 4 imported sessions?'), findsOneWidget);
      expect(c.state.sbg, hasLength(4), reason: 'asked, not done');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(c.state.sbg, hasLength(4));
      expect(find.byKey(const Key('sbg-search')), findsOneWidget);
      // Tapping outside the question does not delete either.
      await fromMenu(tester, 'sbg-delete-all');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(c.state.sbg, hasLength(4));
      expect(find.text('Delete all 4 imported sessions?'), findsNothing);
    });

    screenTest('the sessions are not tiles on the Ready page', (tester) async {
      await fill();
      await c.load();
      tester.view.physicalSize = const Size(420, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c, owner: owner()))));
      await tester.pumpAndSettle();
      for (final s in c.state.sbg) {
        expect(find.byKey(Key('amb-sound-${s.id}')), findsNothing);
      }
      expect(find.byKey(const Key('amb-group-SBG sessions')), findsNothing);
    });

    screenTest('on the other phone: the same list and Play, but no importing and no delete', (tester) async {
      await fill();
      await open(tester, owned: false);
      expect(find.byKey(const Key('sbg-import-folder')), findsNothing);
      expect(find.byKey(const Key('sbg-menu')), findsNothing, reason: 'importing and deleting are done on the phone that plays');
      await openGroup(tester, 'Sleep');
      await tester.tap(find.byKey(Key('sbg-menu-${idOf('Alpha')}')));
      await tester.pumpAndSettle();
      expect(find.text('Preview (a short version)'), findsOneWidget);
      expect(find.text('About this file'), findsNothing);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('Change the picture'), findsNothing, reason: 'the pictures are changed on the phone that plays');
      expect(find.byKey(const Key('sbg-group-picture-Sleep')), findsNothing);
      await tester.tap(find.text('Preview (a short version)'));
      await tester.pumpAndSettle();
      expect(engine.voices.keys, [idOf('Alpha')]);
    });

    screenTest('with none imported the other phone is told where they come from', (tester) async {
      await c.load();
      tester.view.physicalSize = const Size(420, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c))));
      await tester.pumpAndSettle();
      // Without sessions the page is not even listed on the other phone.
      await tester.tap(find.byKey(const Key('amb-title')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('amb-cat-SBG sessions')), findsNothing);
    });
  });
}
