import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/app.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/controller/controller_client.dart';
import 'package:remote_tunes/features/controller/trusted_players.dart';
import 'package:remote_tunes/features/external/control_mode_engine.dart';
import 'package:remote_tunes/features/player/player_core.dart';
import 'package:remote_tunes/features/player/server/player_server.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/player/sleep_timer.dart';
import 'package:remote_tunes/features/ambience/ambience_screen.dart';
import 'package:remote_tunes/features/shell/launcher_shortcuts.dart';
import 'package:remote_tunes/features/karaoke/karaoke_library.dart' show KaraokeLibraryScreen;
import 'package:remote_tunes/features/shell/open_with.dart';
import 'package:remote_tunes/features/library/metadata_extractor.dart';
import 'package:remote_tunes/features/player/visualizer.dart';
import 'package:remote_tunes/providers/connection_providers.dart';
import 'package:remote_tunes/providers/library_providers.dart' show metadataExtractorProvider;
import 'package:remote_tunes/providers/providers.dart';
import 'package:remote_tunes/providers/shell_providers.dart';

import 'helpers/fake_audio_backend.dart';
import 'helpers/memory_eq_store.dart';
import 'package:remote_tunes/features/player/eq/equalizer_controller.dart';

class _FakeTrusted implements TrustedPlayersStore {
  _FakeTrusted(this.items);
  final List<TrustedPlayer> items;
  @override
  Future<List<TrustedPlayer>> load() async => items;
  @override
  Future<void> save(TrustedPlayer player) async {}
  @override
  Future<void> remove(String sessionId) async {}
}

/// A Controller connection that is already up (or not), with no network.
class _FakeClient extends ControllerClient {
  _FakeClient([ControllerClientState state = const ControllerClientState()]) : _fake = state, super();

  ControllerClientState _fake;
  final _c = StreamController<ControllerClientState>.broadcast();
  final resumed = <String>[];
  final sent = <String>[];
  var disconnects = 0;

  void setState(ControllerClientState s) {
    _fake = s;
    _c.add(s);
  }

  @override
  ControllerClientState get current => _fake;

  @override
  Stream<ControllerClientState> get stateStream => _c.stream;

  @override
  Future<void> resumeTrusted({
    required TrustedPlayer player,
    required String deviceName,
    ConnectionMode mode = ConnectionMode.auto,
    String? host,
    int? port,
    String? roomCode,
  }) async {
    resumed.add(player.name);
    setState(ControllerClientState(status: ControllerStatus.connecting, playerName: player.name));
  }

  @override
  Future<void> disconnect() async => disconnects++;

  @override
  Future<void> sendCommand(String action, [Map<String, dynamic> params = const {}]) async =>
      sent.add(action);

  @override
  Future<Map<String, dynamic>> sendCommandForResult(String action,
      [Map<String, dynamic> params = const {}, Duration? timeout]) async {
    if (action != RemoteActions.getArt) sent.add(action);
    return const {};
  }

  @override
  Future<QueueSnapshot> getQueue() async => const QueueSnapshot(items: []);
}

class _FakeShortcuts implements LauncherShortcuts {
  void Function(String type)? choose;
  final names = <String>[];
  @override
  Future<void> listen(void Function(String type) onChosen) async => choose = onChosen;
  @override
  Future<void> set(String ambienceName) async => names.add(ambienceName);
}

class _FakeOpenWith implements OpenWith {
  void Function(String path)? opened;
  String? first;
  @override
  Future<void> listen(void Function(String path) onOpened) async {
    opened = onOpened;
    if (first != null) onOpened(first!);
  }
}

class _Tags implements MetadataExtractor {
  _Tags(this.tags);
  final ExtractedMetadata? tags;
  @override
  Future<ExtractedMetadata> extract(String path) async => tags ?? (throw const FormatException('no tags'));
}

/// The engine runs on real futures: give them a moment, then draw.
Future<void> engineSettle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late FakeAudioBackend backend;
  late PlayerCore core;
  late _FakeClient client;
  late _FakeShortcuts shortcuts;
  late _FakeOpenWith openWith;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    shortcuts = _FakeShortcuts();
    openWith = _FakeOpenWith();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    backend = FakeAudioBackend();
    final repo = LibraryRepository(db);
    final library = RepositoryPlayerLibrary(repo, fileExists: (_) => true);
    final local = QueuePlaybackEngine(backend: backend, fileExists: (_) => true);
    final engine = ControlModeEngine(local: local);
    core = PlayerCore(
      equalizer: EqualizerController(
          backend: backend, store: MemoryEqStore(), outputRoute: () async => 'speaker'),
      engine: engine,
      localEngine: local,
      library: library,
      sleepTimer: SleepTimerService(onFire: engine.pause),
    );
    final id = await repo.addSong(
        title: 'Alpha Song', artist: 'Ann', album: 'First', filePath: '/m/a.mp3', durationSeconds: 200);
    await repo.addSong(
        title: 'Beta Song', artist: 'Bob', album: 'Second', filePath: '/m/b.mp3', durationSeconds: 180);
    await local.playSongs([
      PlayableSong(
          id: id,
          title: 'Alpha Song',
          artist: 'Ann',
          album: 'First',
          filePath: '/m/a.mp3',
          durationSeconds: 200),
      const PlayableSong(
          id: 2,
          title: 'Beta Song',
          artist: 'Bob',
          album: 'Second',
          filePath: '/m/b.mp3',
          durationSeconds: 180),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    client = _FakeClient();
  });

  tearDown(() async {
    await core.dispose();
    await db.close();
  });

  Future<ProviderContainer> open(
    WidgetTester tester, {
    StartMode mode = StartMode.thisPhone,
    List<TrustedPlayer> trusted = const [],
    bool autoStart = false,
    Size size = const Size(520, 1300),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = SettingsRepositoryForTest(db);
    await repo.setStartMode(mode);
    await repo.setRemoteAutoStart(autoStart);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      playerCoreProvider.overrideWith((ref) async => core),
      controllerClientProvider.overrideWithValue(client),
      trustedPlayersStoreProvider.overrideWithValue(_FakeTrusted(trusted)),
      launcherShortcutsProvider.overrideWithValue(shortcuts),
      openWithProvider.overrideWithValue(openWith),
      metadataExtractorProvider.overrideWithValue(
          _Tags(const ExtractedMetadata(title: 'Opened Tune', artist: 'Zed', album: 'Far', durationSeconds: 90))),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const RemoteTunesApp(),
    ));
    // The core and the settings load asynchronously.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return container;
  }

  testWidgets('opens as a music player for this phone, not the role picker', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('source-chip')), findsOneWidget);
    for (final t in ['Now Playing', 'Library', 'Search', 'Queue']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Start as PLAYER'), findsNothing);
    expect(find.text('Alpha Song'), findsWidgets, reason: 'the song playing');
    expect(find.text('Ann · First'), findsOneWidget);
  });

  testWidgets('a file opened from another app plays now, on this phone, and stays out of the library', (tester) async {
    await open(tester);
    expect(find.text('Ann · First'), findsOneWidget);
    openWith.opened!('/cache/opened/Some Tune.mp3');
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Zed · Far'), findsOneWidget);
    expect(find.text('Opened Tune'), findsWidgets);
    expect(core.localEngine.queueSnapshot().items, hasLength(1), reason: 'plays alone');
    expect(await db.select(db.songs).get(), hasLength(2), reason: 'not added to the library');
  });

  test('a file with no tags is named after itself, and is not a library song', () async {
    expect((await openedSong('/c/opened/Rain Song.mp3', _Tags(null))).title, 'Rain Song');
    final song = await openedSong('/c/opened/x.flac', _Tags(const ExtractedMetadata(title: ' ')));
    expect((song.id, song.libraryId, song.artist), (0, null, 'Unknown artist'));
  });

  testWidgets('the Party icon told twice at once (Android can) opens one party, not two', (tester) async {
    await open(tester);
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    shortcuts.choose!(shortcutAmbience);
    await settle();
    // The app is running (on Ambience); the Party icon's word comes twice before the next frame.
    shortcuts.choose!(shortcutPartyIcon);
    shortcuts.choose!(shortcutPartyIcon);
    await settle();
    expect(find.byType(KaraokeLibraryScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(AmbienceScreen, skipOffstage: false), findsNothing);
  });

  testWidgets('the home-screen shortcuts open Ambience or the player, from wherever you were', (tester) async {
    final container = await open(tester);
    expect(shortcuts.names, ['Ambience']);
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.text('Library'));
    await settle();
    await tester.tap(find.byTooltip('Settings'));
    await settle();
    shortcuts.choose!(shortcutAmbience);
    await settle();
    expect(find.byType(AmbienceScreen), findsOneWidget);
    // Chosen again while there: still only one.
    shortcuts.choose!(shortcutAmbience);
    await settle();
    expect(find.byType(AmbienceScreen, skipOffstage: false), findsOneWidget);
    shortcuts.choose!(shortcutKaraoke);
    await settle();
    expect(find.byType(KaraokeLibraryScreen), findsOneWidget);
    expect(find.byType(AmbienceScreen, skipOffstage: false), findsNothing, reason: 'the page before is closed');
    shortcuts.choose!(shortcutPlayer);
    await settle();
    expect(find.byType(KaraokeLibraryScreen, skipOffstage: false), findsNothing);
    expect(find.text('Ann · First'), findsOneWidget, reason: 'Now Playing');
    shortcuts.choose!(shortcutAudiobooks);
    await settle();
    expect(find.text('Audiobooks'), findsOneWidget, reason: 'the list, open');
    expect(find.text('All Songs'), findsNothing);
    for (final (type, title) in [(shortcutOnline, 'Online Library'), (shortcutCloud, 'Cloud Library')]) {
      shortcuts.choose!(type);
      await settle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget, reason: title);
    }
    shortcuts.choose!(shortcutPlayer);
    await settle();
    expect(find.widgetWithText(AppBar, 'Cloud Library'), findsNothing);
    await tester.runAsync(() => container.read(settingsRepositoryProvider).setAmbienceName('Sleep sounds'));
    container.invalidate(settingsProvider);
    await settle();
    expect(shortcuts.names.last, 'Sleep sounds');
  });

  group('the visualizer button on Now Playing', () {
    late bool Function() permissionAsked;

    setUp(() {
      var asked = false;
      permissionAsked = () => asked;
      VisualizerService.requestPermission = () async {
        asked = true;
        return true;
      };
    });
    tearDown(() => VisualizerService.requestPermission = () async => false);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Opens the "more" menu of Now Playing.
    Future<void> more(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('np-more')));
      // Not "until still": the visualizer never is.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('is in the "more" menu, so the row of quick actions stays short', (tester) async {
      await open(tester);
      expect(find.byTooltip('Show the visualizer'), findsNothing);
      expect(find.byTooltip('Set sleep timer'), findsNothing, reason: 'in the menu until a timer runs');
      expect(find.byKey(const Key('cast-music')), findsNothing, reason: 'in the menu until the music is on a TV');
      await more(tester);
      expect(find.text('Show the visualizer'), findsOneWidget);
      expect(find.text('Sleep timer'), findsOneWidget);
      expect(find.text('Play on a TV'), findsOneWidget);
    });

    testWidgets('it fits on a narrow phone too (no overflow)', (tester) async {
      await open(tester, size: const Size(360, 780));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('np-more')), findsOneWidget);
      expect(find.byTooltip('Volume'), findsOneWidget);
    });

    testWidgets('a tap shows it, and again hides it, with no trip to Settings', (tester) async {
      final container = await open(tester);
      expect((await container.read(settingsRepositoryProvider).load()).visualizerEnabled, isFalse);
      await more(tester);
      await tester.tap(find.text('Show the visualizer'));
      await settle(tester);
      expect(permissionAsked(), isTrue, reason: 'Android needs the microphone permission');
      expect((await container.read(settingsRepositoryProvider).load()).visualizerEnabled, isTrue);
      await more(tester);
      await tester.tap(find.text('Hide the visualizer'));
      await settle(tester);
      expect((await container.read(settingsRepositoryProvider).load()).visualizerEnabled, isFalse);
    });

    testWidgets('without the permission it stays off and says why', (tester) async {
      VisualizerService.requestPermission = () async => false;
      final container = await open(tester);
      await more(tester);
      await tester.tap(find.text('Show the visualizer'));
      await settle(tester);
      expect((await container.read(settingsRepositoryProvider).load()).visualizerEnabled, isFalse);
      expect(find.text('The visualizer needs the microphone permission.'), findsOneWidget);
    });
  });

  testWidgets('Now Playing has the same controls as the Controller', (tester) async {
    await open(tester);
    expect(find.byTooltip('Shuffle is off'), findsOneWidget);
    expect(find.byTooltip(RegExp('Repeat:')), findsOneWidget);
    expect(find.byKey(const Key('np-more')), findsOneWidget);
    expect(find.byTooltip('Back 10 seconds'), findsOneWidget);
    expect(find.byTooltip('Show lyrics'), findsOneWidget);
    expect(find.text('Up next'), findsOneWidget, reason: 'the queue peek sheet');
  });

  testWidgets('the buttons play this phone\'s music', (tester) async {
    await open(tester);
    expect(backend.playing, isTrue);
    await tester.tap(find.byTooltip('Pause'));
    await engineSettle(tester);
    expect(backend.playing, isFalse);
    await tester.tap(find.byTooltip('Shuffle is off'));
    await engineSettle(tester);
    expect(core.engine.state.shuffleEnabled, isTrue);
    await tester.tap(find.byTooltip('Next'));
    await engineSettle(tester);
    expect(core.engine.state.title, 'Beta Song');
  });

  testWidgets('the sleep timer works from this screen', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('np-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-sleep')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sleep-ok')));
    await tester.pumpAndSettle();
    expect(core.sleepTimer.isRunning, isTrue);
    expect(core.sleepTimer.secondsLeft, inInclusiveRange(1790, 1800));
    core.sleepTimer.set(null);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the tabs: Library list, Search, Queue, with a mini player under them',
      (tester) async {
    await open(tester);
    expect(find.byTooltip('Previous'), findsNWidgets(1), reason: 'only the big controls');

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('All Songs'), findsOneWidget);
    expect(find.text('Online Library'), findsOneWidget);
    expect(find.text('Play a link'), findsOneWidget);
    expect(find.text('Alpha Song'), findsOneWidget, reason: 'the mini player');
    expect(find.byTooltip('Pause'), findsOneWidget, reason: 'the mini player\'s button');

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Search songs, albums, artists and folders.'), findsOneWidget);

    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    expect(find.text('Beta Song'), findsOneWidget);

    await tester.tap(find.text('Now Playing'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pause'), findsOneWidget, reason: 'no mini player on Now Playing');
  });

  testWidgets('the Library plays and the mini player follows', (tester) async {
    await open(tester);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Songs'));
    await tester.pumpAndSettle();
    expect(find.text('Beta Song'), findsOneWidget);
    await tester.tap(find.text('Beta Song'));
    await engineSettle(tester);
    await tester.pumpAndSettle();
    expect(core.engine.state.title, 'Beta Song');
  });

  testWidgets('left-edge swipe on Now Playing opens the Library tab', (tester) async {
    await open(tester);
    await tester.dragFrom(const Offset(6, 300), const Offset(160, 0));
    await tester.pumpAndSettle();
    expect(find.text('All Songs'), findsOneWidget);
  });

  group('the source chip', () {
    testWidgets('offers this phone, controlling another phone and remote playback',
        (tester) async {
      await open(tester);
      expect(find.text('This phone'), findsNothing, reason: 'at the top it is only an icon');
      expect(find.byTooltip('Where should the music play? Now: This phone'), findsOneWidget);
      await tester.tap(find.byKey(const Key('source-chip')));
      await tester.pumpAndSettle();
      expect(find.text('Where should the music play?'), findsOneWidget);
      for (final (row, title, icon) in [
        ('place-phone', 'This phone', Icons.smartphone_rounded),
        ('place-computer', 'A computer', Icons.computer_rounded),
        ('place-tv', 'A TV', Icons.tv_rounded),
        ('place-other', 'Another phone', Icons.settings_remote_rounded),
        ('place-share', 'Let others control this phone', Icons.cast_rounded),
      ]) {
        expect(find.descendant(of: find.byKey(Key(row)), matching: find.text(title)), findsOneWidget);
        expect(find.descendant(of: find.byKey(Key(row)), matching: find.byIcon(icon)), findsOneWidget);
      }
      expect(find.descendant(of: find.byKey(const Key('place-phone')), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    });

    testWidgets('the switch for letting others control shows when it is on', (tester) async {
      final c = await open(tester);
      expect(c.read(remotePlaybackProvider), isFalse, reason: 'off until the switch');
      await tester.tap(find.byKey(const Key('source-chip')));
      await tester.pumpAndSettle();
      c.read(remotePlaybackProvider.notifier).state = true; // what the switch does
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byKey(const Key('place-share-switch'))).value, isTrue);
      expect(find.textContaining('pairing code'), findsOneWidget);
    });

    testWidgets('nothing listens on the network until the button is pressed', (tester) async {
      final c = await open(tester);
      expect(c.read(remotePlaybackProvider), isFalse);
    });

    testWidgets('a setting can start remote playback when the app opens', (tester) async {
      final c = await open(tester, autoStart: true);
      expect(c.read(remotePlaybackProvider), isTrue);
    });
  });

  group('controlling another phone', () {
    ControllerClientState connected({ConnectionType? route}) => ControllerClientState(
          status: ControllerStatus.connected,
          playerName: 'Living room',
          playback: const PlaybackState(
            title: 'Remote Song',
            artist: 'Far Away',
            album: 'Other',
            durationSeconds: 100,
            queueLength: 3,
            songId: 9,
            isPlaying: true,
          ),
        );

    testWidgets('the same screens show that phone\'s music, with the chip saying so',
        (tester) async {
      final c = await open(tester);
      client.setState(connected());
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Controlling Living room'), findsOneWidget);
      expect(find.text('Remote Song'), findsWidgets);
      expect(find.text('Alpha Song'), findsNothing, reason: 'not this phone\'s song');
      // The same Now Playing controls.
      expect(find.byKey(const Key('np-more')), findsOneWidget);
      expect(find.byTooltip('Shuffle is off'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(client.sent, contains(RemoteActions.toggle));
    });

    testWidgets('going back to this phone from the chip', (tester) async {
      final c = await open(tester);
      client.setState(connected());
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Controlling Living room'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('place-phone')));
      await tester.pumpAndSettle();
      expect(find.text('Controlling Living room'), findsNothing);
      expect(find.text('Alpha Song'), findsWidgets);
    });

    testWidgets('disconnecting returns to this phone\'s music', (tester) async {
      final c = await open(tester);
      client.setState(connected());
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Controlling Living room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(client.disconnects, 1);
      expect(c.read(controlRemoteProvider), isFalse);
    });

    testWidgets('if the other phone goes away, it falls back to this phone', (tester) async {
      final c = await open(tester);
      client.setState(connected());
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pumpAndSettle();
      client.setState(const ControllerClientState(status: ControllerStatus.disconnected));
      await tester.pumpAndSettle();
      expect(c.read(controlRemoteProvider), isFalse);
      expect(find.byTooltip('Where should the music play? Now: This phone'), findsOneWidget);
    });

    testWidgets('while reconnecting the chip says so', (tester) async {
      final c = await open(tester);
      client.setState(ControllerClientState(
        status: ControllerStatus.reconnecting,
        playerName: 'Living room',
        playback: connected().playback,
      ));
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Reconnecting to Living room…'), findsOneWidget);
    });
  });

  group('a pairing request', () {
    testWidgets('shows over whatever is open and goes when it is answered', (tester) async {
      final server = StreamController<PlayerServerState>.broadcast();
      tester.view.physicalSize = const Size(520, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(server.close);
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        playerCoreProvider.overrideWith((ref) async => core),
        controllerClientProvider.overrideWithValue(client),
        trustedPlayersStoreProvider.overrideWithValue(_FakeTrusted(const [])),
        playerServerStateProvider.overrideWith((ref) async* {
          yield const PlayerServerState(running: true);
          yield* server.stream;
        }),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const RemoteTunesApp()));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Browsing the Library when the request arrives.
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Pairing request'), findsNothing);

      server.add(PlayerServerState(
        running: true,
        pending: PendingPairingInfo(
          controllerName: 'Living room phone',
          address: '192.168.1.9',
          connectionType: ConnectionType.local,
          code: '123456',
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
          codeVerified: false,
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Pairing request'), findsOneWidget);
      expect(find.text('Living room phone wants to control this Player.'), findsOneWidget);
      expect(find.text('123456'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);

      // Answered elsewhere / expired: the dialog goes by itself.
      server.add(const PlayerServerState(running: true));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Pairing request'), findsNothing);
    });
  });

  group('the menu', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
    }

    testWidgets('lists the shortcuts and the other pages', (tester) async {
      await open(tester);
      await openMenu(tester);
      for (final t in [
        'Now Playing', 'Lyrics', 'Library', 'Playlists', 'Search', 'Queue',
        'Equalizer', 'Remote playback', 'Settings', "What's new", 'Help'
      ]) {
        expect(find.descendant(of: find.byType(Drawer), matching: find.text(t)), findsOneWidget,
            reason: t);
      }
    });

    testWidgets('Playlists opens the Library straight on the playlists', (tester) async {
      await open(tester);
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Playlists')));
      await tester.pumpAndSettle();
      expect(find.text('New playlist'), findsOneWidget);
      expect(find.text('All Songs'), findsNothing, reason: 'not the category list');
    });

    testWidgets('Library opens the category list', (tester) async {
      await open(tester);
      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Library')));
      await tester.pumpAndSettle();
      expect(find.text('All Songs'), findsOneWidget);
    });

    testWidgets('Queue and Search switch tabs', (tester) async {
      await open(tester);
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Queue')));
      await tester.pumpAndSettle();
      expect(find.text('Beta Song'), findsOneWidget);
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Search')));
      await tester.pumpAndSettle();
      expect(find.text('Search songs, albums, artists and folders.'), findsOneWidget);
    });

    testWidgets('Lyrics goes to Now Playing and shows the lyrics instead of the cover',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Lyrics')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byTooltip('Show cover'), findsOneWidget, reason: 'the lyrics are showing');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Help and What\'s new open their pages', (tester) async {
      await open(tester);
      await openMenu(tester);
      await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Help')));
      await tester.pumpAndSettle();
      expect(find.text('Use something else as the remote'), findsOneWidget);
      expect(find.text('Playing your music'), findsOneWidget);
    });

    testWidgets('the equalizer is for this phone only, so controlling another hides it',
        (tester) async {
      final c = await open(tester);
      client.setState(const ControllerClientState(
        status: ControllerStatus.connected,
        playerName: 'Living room',
        playback: PlaybackState(title: 'Remote', songId: 9),
      ));
      c.read(controlRemoteProvider.notifier).state = true;
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.descendant(of: find.byType(Drawer), matching: find.text('Equalizer')), findsNothing);
    });
  });

  group('when the app opens', () {
    final trusted = TrustedPlayer(
      sessionId: 's1',
      token: 't',
      peerId: 'p',
      name: 'Living room',
      host: '192.168.1.5',
      port: 8765,
      lastUsed: DateTime(2026),
    );

    testWidgets('"Control my last Player" reconnects to it', (tester) async {
      final c = await open(tester, mode: StartMode.lastPlayer, trusted: [trusted]);
      expect(client.resumed, ['Living room']);
      expect(c.read(controlRemoteProvider), isTrue);
    });

    testWidgets('this phone\'s music does not reconnect to anything', (tester) async {
      await open(tester, trusted: [trusted]);
      expect(client.resumed, isEmpty);
    });

    testWidgets('with no Player used before, it just stays on this phone', (tester) async {
      await open(tester, mode: StartMode.lastPlayer);
      expect(client.resumed, isEmpty);
      expect(find.byTooltip('Where should the music play? Now: This phone'), findsOneWidget);
    });
  });
}

/// The real settings repository on the test database.
class SettingsRepositoryForTest {
  SettingsRepositoryForTest(this._db);
  final AppDatabase _db;

  Future<void> setStartMode(StartMode m) => _put('start_mode', m.name);
  Future<void> setRemoteAutoStart(bool v) => _put('remote_auto_start', v.toString());

  Future<void> _put(String key, String value) => _db.customStatement(
      "INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, strftime('%s','now'))",
      [key, value]);
}
