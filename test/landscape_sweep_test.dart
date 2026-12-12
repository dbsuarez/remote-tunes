import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/app.dart';
import 'package:remote_tunes/core/app_orientation.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/controller/controller_client.dart';
import 'package:remote_tunes/features/controller/trusted_players.dart';
import 'package:remote_tunes/features/external/control_mode_engine.dart';
import 'package:remote_tunes/features/music/landscape_player.dart';
import 'package:remote_tunes/features/player/eq/equalizer_controller.dart';
import 'package:remote_tunes/features/player/player_core.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/player/sleep_timer.dart';
import 'package:remote_tunes/features/shell/launcher_shortcuts.dart';
import 'package:remote_tunes/features/shell/open_with.dart';
import 'package:remote_tunes/providers/connection_providers.dart';
import 'package:remote_tunes/providers/providers.dart';

import 'helpers/fake_audio_backend.dart';
import 'helpers/memory_eq_store.dart';

/// Every screen of the phone app fits, on a phone held upright and on its side, and on a tablet both ways: nothing
/// "overflowed", and no words outside the screen other than in a list that scrolls. With SHOTS set to a folder in the
/// environment each screen is also drawn there (in real letters), to look at.

class _NoTrusted implements TrustedPlayersStore {
  @override
  Future<List<TrustedPlayer>> load() async => const [];
  @override
  Future<void> save(TrustedPlayer player) async {}
  @override
  Future<void> remove(String sessionId) async {}
}

class _NoShortcuts implements LauncherShortcuts {
  @override
  Future<void> listen(void Function(String type) onChosen) async {}
  @override
  Future<void> set(String ambienceName) async {}
}

class _NoOpenWith implements OpenWith {
  @override
  Future<void> listen(void Function(String path) onOpened) async {}
}

const _long = 'Bohemian Rhapsody (Remastered 2011) [Live at Wembley Stadium, 1986]';
const _who = 'Queen and the Very Long Named Royal Philharmonic Orchestra';

/// The screens: (name, the size in logical pixels, pixels per point).
const sizes = [
  ('phone-side', Size(892, 412), 2.75),
  ('phone-up', Size(412, 892), 2.75),
  ('tablet-side', Size(1280, 800), 2.0),
  ('tablet-up', Size(800, 1280), 2.0),
];

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final shots = Platform.environment['SHOTS'];
  final only = Platform.environment['SWEEP_ONLY'];

  setUpAll(() async {
    if (shots == null) return;
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, files) in [('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf']), ('MaterialIcons', ['materialicons-regular.otf'])]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(File('$fonts/$f').readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  });

  late AppDatabase db;
  late PlayerCore core;

  setUp(() async {
    AppOrientation.reset();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final backend = FakeAudioBackend();
    final repo = LibraryRepository(db);
    final library = RepositoryPlayerLibrary(repo, fileExists: (_) => true);
    final local = QueuePlaybackEngine(backend: backend, fileExists: (_) => true);
    final engine = ControlModeEngine(local: local);
    core = PlayerCore(
      equalizer: EqualizerController(backend: backend, store: MemoryEqStore(), outputRoute: () async => 'speaker'),
      engine: engine,
      localEngine: local,
      library: library,
      sleepTimer: SleepTimerService(onFire: engine.pause),
    );
    final songs = <PlayableSong>[];
    for (var i = 0; i < 30; i++) {
      final title = i == 0 ? _long : 'Song number $i with a name';
      final id = await repo.addSong(title: title, artist: i.isEven ? _who : 'Ann', album: 'Album ${i % 4}', filePath: '/m/$i.mp3', durationSeconds: 200 + i);
      songs.add(PlayableSong(id: id, title: title, artist: i.isEven ? _who : 'Ann', album: 'Album ${i % 4}', filePath: '/m/$i.mp3', durationSeconds: 200 + i));
    }
    await local.playSongs(songs);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  tearDown(() async {
    await core.dispose();
    await db.close();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester, Size size, double ratio) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      playerCoreProvider.overrideWith((ref) async => core),
      controllerClientProvider.overrideWithValue(ControllerClient()),
      trustedPlayersStoreProvider.overrideWithValue(_NoTrusted()),
      launcherShortcutsProvider.overrideWithValue(_NoShortcuts()),
      openWithProvider.overrideWithValue(_NoOpenWith()),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: Theme(data: ThemeData(fontFamily: shots == null ? null : 'Roboto'), child: const RemoteTunesApp()),
    ));
    await settle(tester, 6);
  }

  /// A phone turned on its side opens the sideways player by itself (seen as 'now-playing'): the other pages are behind it.
  Future<void> closeSideways(WidgetTester tester) async {
    if (find.byType(LandscapePlayer).evaluate().isEmpty) return;
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  /// From the shell: the menu, then one of its lines.
  Future<void> fromMenu(WidgetTester tester, String line) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await settle(tester, 2);
    final item = find.descendant(of: find.byType(Drawer), matching: find.text(line));
    await tester.scrollUntilVisible(item, 80, scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first);
    await tester.pump();
    await tester.tap(item);
    await settle(tester, 6);
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.descendant(of: find.byWidgetPredicate((w) => w is NavigationBar || w is NavigationRail), matching: find.text(name)).first);
    await settle(tester);
  }

  final visits = <String, Future<void> Function(WidgetTester tester)>{
    'now-playing': (t) async {},
    'now-playing-page': (t) async {},
    'library': (t) => tab(t, 'Library'),
    'search': (t) => tab(t, 'Search'),
    'queue': (t) => tab(t, 'Queue'),
    'all-songs': (t) async {
      await tab(t, 'Library');
      await t.tap(find.text('All Songs'));
      await settle(t);
    },
    'albums': (t) async {
      await tab(t, 'Library');
      await t.tap(find.text('Albums'));
      await settle(t);
    },
    'selecting': (t) async {
      await tab(t, 'Library');
      await t.tap(find.text('All Songs'));
      await settle(t);
      await t.longPress(find.byType(ListTile).at(1));
      await settle(t);
    },
    'sleep-timer': (t) async {
      await t.tap(find.byKey(const Key('np-more')));
      await settle(t, 2);
      await t.tap(find.text('Sleep timer'));
      await settle(t);
    },
    'menu': (t) async {
      await t.tap(find.byTooltip('Open navigation menu'));
      await settle(t, 6);
    },
    'settings': (t) => fromMenu(t, 'Settings'),
    'equalizer': (t) => fromMenu(t, 'Equalizer'),
    'settings-playback': (t) async {
      await fromMenu(t, 'Settings');
      await t.tap(find.text('Playback and sound'));
      await settle(t);
    },
    'insights': (t) => fromMenu(t, 'Insights'),
    'remote-playback': (t) => fromMenu(t, 'Remote playback'),
    'skins': (t) => fromMenu(t, 'Skin settings'),
    'whats-new': (t) => fromMenu(t, "What's new"),
    'help': (t) => fromMenu(t, 'Help'),
    'karaoke': (t) => fromMenu(t, 'Karaoke'),
    'ambience': (t) => fromMenu(t, 'Ambience'),
    'computer': (t) => fromMenu(t, 'Play on a computer'),
  };

  testWidgets('a phone turned on its side opens the sideways player, and stood up again it closes', (tester) async {
    await open(tester, const Size(412, 892), 2.75);
    expect(find.byType(LandscapePlayer), findsNothing);
    tester.view.physicalSize = const Size(892, 412) * 2.75;
    await settle(tester, 6);
    expect(find.byType(LandscapePlayer), findsOneWidget);
    tester.view.physicalSize = const Size(412, 892) * 2.75;
    await settle(tester, 6);
    expect(find.byType(LandscapePlayer), findsNothing, reason: 'stood up, the normal Now Playing is back');
    tester.view.physicalSize = const Size(892, 412) * 2.75;
    await settle(tester, 6);
    expect(find.byType(LandscapePlayer), findsOneWidget, reason: 'and it opens again at the next turn');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final (sizeName, size, ratio) in sizes) {
    for (final MapEntry(key: name, value: visit) in visits.entries) {
      final skip = only != null && !'$sizeName/$name'.contains(only);
      testWidgets('$sizeName: $name', skip: skip, (tester) async {
        await open(tester, size, ratio);
        if (name != 'now-playing') await closeSideways(tester);
        await visit(tester);
        if (shots != null) {
          await expectLater(find.byType(RemoteTunesApp), matchesGoldenFile(Uri.file('$shots/$sizeName/$name.png')));
        }
        expect(tester.takeException(), isNull);
        // No words outside the screen, other than those of a list that scrolls (or of a page behind this one).
        final screen = (Offset.zero & size).inflate(1);
        for (final e in find.byType(RichText).evaluate()) {
          if (Scrollable.maybeOf(e) != null) continue;
          if (!(ModalRoute.of(e)?.isCurrent ?? true) && ModalRoute.of(e) is! PopupRoute) continue;
          final box = e.renderObject! as RenderParagraph;
          if (!box.attached || !box.hasSize || box.text.toPlainText().trim().isEmpty) continue;
          final at = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
          if (at.width <= 0 || at.height <= 0) continue;
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: '"${box.text.toPlainText()}" is at $at, the screen is $screen');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });
    }
  }
}
