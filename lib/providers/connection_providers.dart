import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/online/relay.dart';
import '../core/online/room_code.dart';
import '../core/protocol/protocol.dart';
import '../core/transport/local_websocket_transport.dart';
import '../data/repositories/drift_queue_store.dart';
import '../features/ambience/ambience_controller.dart';
import '../features/ambience/ambience_phone.dart';
import '../features/ambience/ambience_session.dart';
import '../features/ambience/ambience_music.dart';
import 'package:path_provider/path_provider.dart';

import '../features/group/group_native.dart';
import '../data/repositories/online_history_repository.dart';
import '../data/repositories/paired_controllers_store.dart';
import '../data/repositories/settings_repository.dart';
import '../features/computer/computer_screen.dart' show computerShareProvider;
import '../features/controller/controller_client.dart';
import '../features/controller/discovery.dart';
import '../features/controller/trusted_players.dart';
import '../core/models/enums.dart' show ControlMode, ReplayGainMode;
import '../features/library/loudness_meter.dart' show LoudnessAsItPlays;
import '../features/external/control_mode_engine.dart';
import '../features/external/external_app_engine.dart';
import '../features/external/external_media.dart';
import '../features/online/online_relay_host.dart';
import '../features/online/online_setup.dart';
import '../features/online/online_status.dart';
import '../features/online/online_transport.dart';
import '../features/online/supabase_relay.dart';
import '../features/player/audio/audio_backend.dart';
import '../features/player/audio/audio_format.dart';
import '../features/player/audio/crossfade_backend.dart';
import '../features/player/audio/soloud_backend.dart';
import '../features/player/silence_finder.dart';
import '../features/player/audio/player_audio_handler.dart';
import '../features/player/eq/equalizer_controller.dart';
import '../features/player/eq/sound_effects.dart';
import '../features/player/eq/settings_eq_store.dart';
import '../features/player/play_modes_saver.dart';
import '../features/player/player_core.dart';
import '../features/player/player_host.dart';
import '../features/player/sleep_timer.dart';
import '../features/music/sleep_timer_dialog.dart';
import '../features/player/queue_playback_engine.dart';
import '../features/player/server/player_advertiser.dart';
import '../features/player/server/player_library.dart';
import '../features/player/audiobook_tracker.dart';
import '../features/player/visualizer.dart';
import '../features/player/server/player_server.dart';
import 'library_providers.dart';
import 'providers.dart';

// ------------------------------------------------------------------- Player

/// What plays this phone's own music, whether or not other phones are allowed
/// to control it: the audio engine, the library, the media notification and the
/// sleep timer. Lives as long as the app does.
final playerCoreProvider = FutureProvider<PlayerCore>((ref) async {
  final settings = await ref.watch(settingsRepositoryProvider).load();

  final library = RepositoryPlayerLibrary(
    ref.watch(libraryRepositoryProvider),
    history: OnlineHistoryRepository(ref.watch(databaseProvider)),
    lyrics: ref.watch(lyricsServiceProvider),
  );
  // Two players, so a song can fade into the next (Settings > Crossfade); or, when the owner chose it in
  // Settings, the experimental studio engine (chosen when the app starts).
  final AudioBackend backend = settings.studioEngine
      ? SoLoudBackend()
      : CrossfadeBackend(JustAudioBackend(), JustAudioBackend());
  // The visualizer follows whichever of the two players is audible.
  VisualizerService.currentSessionId = () => backend.audioSessionId;
  // The studio engine tells its own: Android's visualizer cannot hear it.
  VisualizerService.currentTap = backend is StudioEngine ? (backend as StudioEngine).spectrum : null;
  // Audiobooks: which songs they are, and where each was left.
  final audiobooks = AudiobookTracker(
    ref.watch(libraryRepositoryProvider),
    enabled: () => ref.read(settingsProvider).valueOrNull?.rememberAudiobooks ?? true,
  );
  // (Its list is read when the screen opens: see AppShell.)
  // With the Player's even loudness on, a song with no loudness is measured the first time it plays (no long job first).
  final repo = ref.watch(libraryRepositoryProvider);
  final asItPlays = LoudnessAsItPlays(
    meter: ref.watch(loudnessMeterProvider),
    songOf: (id) async {
      final s = await repo.songById(id);
      return s == null ? null : (path: s.filePath, gainDb: s.replayGainDb);
    },
    save: (id, db) => repo.updateSongTags(id, replayGainDb: db),
    enabled: () => (ref.read(settingsProvider).valueOrNull?.replayGainMode ?? ReplayGainMode.off) != ReplayGainMode.off,
  );
  final localEngine = QueuePlaybackEngine(
    audiobooks: audiobooks,
    backend: backend,
    initialVolume: settings.defaultVolume,
    onSongStarted: (id) {
      unawaited(library.markPlayed(id).catchError((Object _) {}));
      unawaited(asItPlays.started(id));
    },
    onSongSkipped: (id) => unawaited(library.markSkipped(id).catchError((Object _) {})),
    // The play log, unless it is switched off in Settings.
    onSongEnded: (id, startedAt, heard, outcome) => unawaited(() async {
      try {
        if ((await ref.read(settingsRepositoryProvider).load()).playHistory) {
          await library.recordPlayEvent(id, startedAt, heard, outcome);
        }
      } catch (_) {}
    }()),
    onStreamStarted: (s) => unawaited(library.recordStream(s).catchError((Object _) {})),
    queueStore: DriftQueueStore(ref.watch(databaseProvider)),
    formatReader: AudioFormatReader().describe,
    soundEnd: SilenceFinder().find,
  );
  ref.onDispose(localEngine.followEdits(ref.watch(libraryRepositoryProvider)).cancel);
  unawaited(localEngine.setReplayGainMode(settings.replayGainMode));
  unawaited(localEngine.setCrossfade(settings.crossfadeSeconds));
  unawaited(localEngine.setSkipSilence(settings.skipSilence));
  // Shuffle and repeat come back as they were left (and are kept whenever they
  // change).
  try {
    await localEngine.setShuffle(settings.shuffleEnabled);
    await localEngine.setRepeatMode(settings.repeatMode);
  } catch (_) {}
  final playModes = PlayModesSaver(
    engine: localEngine,
    store: ref.watch(settingsRepositoryProvider),
    shuffle: settings.shuffleEnabled,
    repeat: settings.repeatMode,
  )..start();
  ref.onDispose(playModes.dispose);
  // The queue is kept between runs: pick up where it was, paused.
  try {
    await localEngine.restoreQueue();
  } catch (_) {}
  // External App Control (Phase 5) exists only if the user opted in. With the
  // default settings, no other app is ever looked at.
  final engine = ControlModeEngine(
    local: localEngine,
    external: settings.externalAppControlEnabled
        ? ExternalAppEngine(bridge: ref.watch(externalMediaBridgeProvider))
        : null,
  );
  // The Android media session (notification, lock screen, headset buttons).
  // If it can't start, the player still works without a notification.
  final handler = await PlayerAudioService.ensureStarted();
  // The RemoteTunes notification mirrors RemoteTunes' own player only; another
  // app has its own notification.
  handler?.attach(localEngine);
  // A heart button on the lock screen / notification for the song playing.
  try {
    await library.preloadFavorites();
  } catch (_) {}
  handler?.isFavorite = library.isFavorite;
  handler?.setFavorite = library.setFavorite;
  final sleep = SleepTimerService(
    onFire: engine.pause,
    // Another app's song cannot be waited for: it is paused when the time is up.
    afterSong: (done) async =>
        engine.controlMode == ControlMode.local && await localEngine.stopAfterSong(done),
    cancelAfterSong: localEngine.cancelStopAfterSong,
    // The music on this phone fades out over the last half minute (another app's cannot be).
    fade: (share) async {
      if (engine.controlMode == ControlMode.local) await localEngine.setSleepFade(share);
    },
    fadeOn: () => SleepTimerMemory.fade,
  );
  // What the sleep timer's dialog was set to last.
  SleepTimerMemory.minutes = settings.sleepMinutes;
  SleepTimerMemory.finishSong = settings.sleepFinishSong;
  SleepTimerMemory.fade = settings.sleepFade;
  final settingsKeeper = ref.watch(settingsRepositoryProvider);
  SleepTimerMemory.save = settingsKeeper.setSleepTimerChoice;
  SleepTimerMemory.saveFade = settingsKeeper.setSleepFade;

  final settingsRepo = ref.watch(settingsRepositoryProvider);
  final equalizer = EqualizerController(
    backend: backend,
    store: SettingsEqStore(settingsRepo),
    outputRoute: MethodChannelGroupNative().outputRoute,
  );
  // The phone sets its equalizer up when the first song loads; this waits for
  // that, then applies the saved settings.
  unawaited(equalizer.init());
  // The phone offers its bands only once a song is loaded, and after a cold start may not answer in
  // time: applied again whenever music begins.
  applyEqualizerWhenMusicBegins(equalizer, localEngine);
  // Bass boost and stereo width: apart from the equalizer, and nothing is attached to the sound until
  // one of them is switched on.
  final effects = SoundEffectsController(backend: backend, store: SettingsEqStore(settingsRepo), rooms: backend is StudioEngine);
  unawaited(effects.init());
  applyEffectsWhenMusicBegins(effects, localEngine);

  // Ambience Mode: nothing is loaded until it is used.
  final ambienceEngine = SoLoudAmbienceEngine();
  final ambience = AmbienceController(
    engine: ambienceEngine,
    files: PhoneAmbienceFiles(() async => Directory('${(await getApplicationDocumentsDirectory()).path}/ambience')),
    store: SettingsAmbienceStore(settingsRepo),
    pauseMusic: () async {
      try {
        if (localEngine.state.isPlaying) await localEngine.pause();
      } catch (_) {}
    },
    music: PlayerAmbienceMusic(localEngine),
  );
  ambienceEngine.onMustPause = ambience.pause;
  // Read now, so a bedtime schedule is watched from the start.
  unawaited(ambience.load().catchError((Object _) {}));
  final disconnectAmbience = connectAmbience(ambience, localEngine, handler,
      name: () => ref.read(settingsProvider).valueOrNull?.ambienceName ?? AppSettings.defaultAmbienceName);
  ref.onDispose(() {
    disconnectAmbience();
    unawaited(ambience.stop().whenComplete(ambience.dispose));
  });

  final core = PlayerCore(
    ambience: ambience,
    equalizer: equalizer,
    effects: effects,
    engine: engine,
    localEngine: localEngine,
    library: library,
    audioHandler: handler,
    audiobooks: audiobooks,
    sleepTimer: sleep,
    backend: backend,
  );
  ref.onDispose(() => core.dispose());
  return core;
});

/// Lets other phones control this one: the local server + mDNS advertising
/// (unless the mode is Online only), and the online room (if the mode and
/// settings allow). Runs only while something watches it (the "Start remote
/// playback" switch keeps it watched), on top of [playerCoreProvider], so
/// stopping it never stops the music.
///
/// Local mode never depends on Supabase: with default settings nothing online
/// is created.
final playerHostProvider = FutureProvider.autoDispose<PlayerHost>((ref) async {
  final core = await ref.watch(playerCoreProvider.future);
  final settings = await ref.watch(settingsRepositoryProvider).load();
  final plan = PlayerOnlinePlan.forMode(settings.connectionMode, settings);

  final engine = core.engine;
  final server = PlayerServer(
    engine: engine,
    deviceName: settings.deviceName,
    port: settings.lastPlayerPort,
    store: DriftPairedControllersStore(ref.watch(databaseProvider)),
    advertiser: plan.runLocal ? BonsoirPlayerAdvertiser() : null,
    library: core.library,
    ambience: core.ambience,
    computerLink: () async {
      final share = ref.read(computerShareProvider);
      final now = await ref.read(settingsRepositoryProvider).load();
      return share.link(
        mayStart: now.remoteComputerStart,
        start: () => share.start(core.library, now.deviceName, engine: core.engine, sleepTimer: core.sleepTimer),
      );
    },
    // Where group play's Auto-align click track is written.
    scratchDir: await getTemporaryDirectory(),
    enableLocal: plan.runLocal,
    // If the local port is busy but online is on, carry on online.
    continueWithoutLocal: plan.runOnline,
    sleepTimer: core.sleepTimer,
  );

  // The room code is kept between runs so trusted Controllers can find this
  // Player online again. "Forget all" on the Player screen makes a new one.
  String? roomCode;
  if (plan.runOnline) {
    final repo = ref.watch(settingsRepositoryProvider);
    final saved = await repo.loadPlayerRoomCode();
    if (saved != null && RoomCode.isValid(saved)) {
      roomCode = saved;
    } else {
      roomCode = RoomCode.generate();
      await repo.savePlayerRoomCode(roomCode);
    }
  }
  if (roomCode != null) {
    // Set before start() so the local advertisement can include the room.
    server.updateOnline(
      OnlineRelayInfo(roomCode: roomCode, phase: OnlinePhase.connecting),
    );
  }

  SupabaseRelayFactory? relayFactory;
  OnlineRelayHost? relay;
  if (roomCode != null) {
    relayFactory = SupabaseRelayFactory(
      url: settings.supabaseUrl!.trim(),
      anonKey: settings.supabaseAnonKey!.trim(),
    );
    relay = OnlineRelayHost(
      channelFactory: relayFactory.call,
      roomCode: roomCode,
      onPeer: server.acceptConnection,
      onStatus: server.updateOnline,
    );
  }

  // The engine and the media session belong to the core: stopping remote
  // playback only stops the server and the online room.
  // While other phones may control this one, the media service stays in the
  // foreground even when nothing plays.
  core.audioHandler?.keepAlive = true;
  ref.onDispose(() => core.audioHandler?.keepAlive = false);

  final host = PlayerHost(
    engine: engine,
    server: server,
    relay: relay,
    relayFactory: relayFactory,
    onlineProblem: plan.problem,
    ownsEngine: false,
  );
  ref.onDispose(() => host.dispose());
  // While a Controller plays along (group play), this Player stays awake with
  // its Wi-Fi in a fast mode: power saving adds jittery delay that spoils the
  // timing.
  final groupNative = MethodChannelGroupNative();
  var groupLocked = false;
  final groupSub = server.stateStream.listen((st) {
    if (st.groupJoined != groupLocked) {
      groupLocked = st.groupJoined;
      unawaited(groupNative.setLocks(enabled: groupLocked));
    }
  });
  ref.onDispose(() {
    unawaited(groupSub.cancel());
    if (groupLocked) unawaited(groupNative.setLocks(enabled: false));
  });
  await server.start();
  // Joining the room can take seconds (or fail when offline); the Player UI
  // follows its status instead of waiting here.
  if (relay != null) unawaited(relay.start());
  return host;
});

final playerServerStateProvider =
    StreamProvider.autoDispose<PlayerServerState>((ref) async* {
  final host = await ref.watch(playerHostProvider.future);
  yield host.server.current;
  yield* host.server.stateStream;
});

final playerPlaybackProvider =
    StreamProvider.autoDispose<PlaybackState>((ref) async* {
  // This phone's own player, with or without remote playback running.
  final core = await ref.watch(playerCoreProvider.future);
  yield core.engine.state;
  yield* core.engine.states;
});

/// The link to other music apps on this phone (Android media sessions).
/// Overridable in tests (the real one needs the Android side).
final externalMediaBridgeProvider = Provider<ExternalMediaBridge>(
  (ref) => MethodChannelExternalMediaBridge(),
);

// --------------------------------------------------------------- Controller

/// The Controller connection. This is the only place that picks the concrete
/// transports: the local WebSocket (dart:io) and the Supabase relay. A future
/// web Controller would supply its own.
final controllerClientProvider = Provider<ControllerClient>((ref) {
  SupabaseRelayFactory? cached;
  String? cachedKey;

  /// A relay factory for the *current* settings (they may change while the app
  /// runs). If the online relay isn't set up, joining fails with the reason.
  RelayChannelFactory relayForCurrentSettings() {
    final s = ref.read(settingsProvider).valueOrNull ?? const AppSettings();
    final availability = OnlineAvailability.evaluate(s);
    if (!availability.usable) {
      return (_) => UnavailableRelayChannel(availability.problem!);
    }
    final key = '${s.supabaseUrl}|${s.supabaseAnonKey}';
    if (cachedKey != key) {
      cached?.dispose();
      cached = SupabaseRelayFactory(
        url: s.supabaseUrl!.trim(),
        anonKey: s.supabaseAnonKey!.trim(),
      );
      cachedKey = key;
    }
    return cached!.call;
  }

  final client = ControllerClient(
    transportFactory: (host, port) =>
        LocalWebSocketTransport(host: host, port: port),
    onlineTransportFactory: (roomCode, peerId) => OnlineTransport(
      channelFactory: relayForCurrentSettings(),
      roomCode: roomCode,
      peerId: peerId,
    ),
  );
  ref.onDispose(() {
    client.dispose();
    cached?.dispose();
  });
  return client;
});

/// Players this phone trusts (reconnect without pairing again).
final trustedPlayersStoreProvider =
    Provider<TrustedPlayersStore>((ref) => PrefsTrustedPlayersStore());

final controllerStateProvider = StreamProvider<ControllerClientState>((ref) async* {
  final client = ref.watch(controllerClientProvider);
  yield client.current;
  yield* client.stateStream;
});

/// Overridable in tests (the real one needs the Android NSD plugin).
final playerDiscoveryProvider =
    Provider<PlayerDiscovery>((ref) => BonsoirPlayerDiscovery());

final discoveredPlayersProvider =
    StreamProvider.autoDispose<List<DiscoveredPlayer>>((ref) {
  return ref.watch(playerDiscoveryProvider).discover();
});

/// "Test online relay" in Settings. Overridable in tests.
final relayTesterProvider =
    Provider<Future<RelayTestResult> Function(AppSettings)>((ref) {
  return (settings) async {
    final availability = OnlineAvailability.evaluate(settings);
    if (!availability.usable) return RelayTestResult.failed(availability.problem!);
    final factory = SupabaseRelayFactory(
      url: settings.supabaseUrl!.trim(),
      anonKey: settings.supabaseAnonKey!.trim(),
    );
    try {
      return await testRelayConnection(factory.call);
    } finally {
      await factory.dispose();
    }
  };
});
