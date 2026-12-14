import 'dart:convert';
import '../../core/theme/skin.dart';
import 'package:drift/drift.dart';

import '../../core/constants.dart';
import '../../core/song_list_style.dart';
import '../../core/song_list_look.dart';
import '../../core/models/enums.dart';
import '../../core/online_defaults.dart';
import '../database/app_database.dart';

/// Keys from docs/03_DATA_MODEL.md.
class SettingKeys {
  SettingKeys._();

  static const deviceName = 'device_name';
  static const defaultVolume = 'default_volume';
  static const repeatMode = 'repeat_mode';
  static const shuffleEnabled = 'shuffle_enabled';
  static const externalAppControlEnabled = 'external_app_control_enabled';
  static const lastPlayerPort = 'last_player_port';
  static const connectionMode = 'connection_mode';
  static const onlineRelayEnabled = 'online_relay_enabled';
  static const supabaseUrl = 'supabase_url';
  static const supabaseAnonKey = 'supabase_anon_key';
  static const playerRoomCode = 'player_room_code';
  static const songListSize = 'song_list_size';
  static const hapticsEnabled = 'haptics_enabled';
  static const accentFromArt = 'accent_from_art';
  static const autoUpdateCheck = 'auto_update_check';
  static const lyricsEnabled = 'lyrics_enabled';
  static const pendingUpdate = 'pending_update';
  static const startMode = 'start_mode';
  static const replayGainMode = 'replay_gain_mode';
  static const crossfadeSeconds = 'crossfade_seconds';
  static const skipSilence = 'skip_silence';
  static const studioEngine = 'studio_engine';
  static const sleepMinutes = 'sleep_minutes';
  static const sleepFinishSong = 'sleep_finish_song';
  static const sleepFade = 'sleep_fade';
  static const sleepMost = 'sleep_most';
  static const queueSortRewrites = 'queue_sort_rewrites';
  static const swipeNowPlaying = 'swipe_now_playing';
  static const landscapeNowPlaying = 'landscape_now_playing';
  static const coverColours = 'cover_colours';
  static const turnWithPhone = 'turn_with_phone';
  static const lyricsStage = 'lyrics_stage_fullscreen';
  static const lyricsStagePortrait = 'lyrics_stage_portrait';
  static const stagePartsUpright = 'lyrics_stage_parts_upright';
  static const stagePartsSideways = 'lyrics_stage_parts_sideways';
  static const skinId = 'skin_id';
  static const queueScrollToCurrent = 'queue_scroll_to_current';
  static const visualizer = 'visualizer';
  static const visualizerStyle = 'visualizer_style';
  static const visualizerOnCover = 'visualizer_on_cover';
  static const visualizerCoverPosition = 'visualizer_cover_position';
  static const listLooks = 'list_looks';
  static const rescanOnOpen = 'rescan_on_open';
  static const ambienceName = 'ambience_name';
  static const youTubeName = 'youtube_name';
  static const playHistory = 'play_history';
  static const rememberAudiobooks = 'remember_audiobooks';
  static const onlineSuggestions = 'online_suggestions';
  static const customSkins = 'custom_skins';
  static const remoteAutoStart = 'remote_auto_start';
  static const remoteComputerStart = 'remote_computer_start';
  static const searchHistory = 'search_history';
  static const lastUpdateCheck = 'last_update_check';
}

List<Skin> _decodeSkins(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final v = jsonDecode(raw);
    if (v is! List) return const [];
    final out = <Skin>[];
    for (final e in v) {
      if (e is! String) continue;
      try {
        out.add(Skin.parse(e));
      } on SkinException {
        // A damaged one is skipped.
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

List<String> _decodeList(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final v = jsonDecode(raw);
    return v is List ? [for (final e in v) if (e is String) e] : const [];
  } catch (_) {
    return const [];
  }
}

/// Immutable snapshot of all settings, with defaults for missing keys.
class AppSettings {
  const AppSettings({
    this.deviceName = AppConstants.defaultDeviceName,
    this.connectionMode = ConnectionMode.auto,
    this.onlineRelayEnabled = false,
    this.supabaseUrl,
    this.supabaseAnonKey,
    this.defaultVolume = AppConstants.defaultVolume,
    this.repeatMode = RepeatMode.off,
    this.shuffleEnabled = false,
    this.externalAppControlEnabled = false,
    this.lastPlayerPort = AppConstants.defaultPlayerPort,
    this.songListSize = SongListSize.small,
    this.hapticsEnabled = true,
    this.accentFromArt = true,
    this.autoUpdateCheck = true,
    this.lyricsEnabled = true,
    this.pendingUpdate = false,
    this.startMode = StartMode.thisPhone,
    this.replayGainMode = ReplayGainMode.off,
    this.crossfadeSeconds = 0,
    this.skipSilence = true,
    this.studioEngine = false,
    this.sleepMinutes = 30,
    this.sleepFinishSong = false,
    this.sleepFade = true,
    this.sleepMost = 120,
    this.swipeNowPlaying = false,
    this.landscapeNowPlaying = true,
    this.coverColours = true,
    this.turnWithPhone = true,
    this.lyricsStage = true,
    this.lyricsStagePortrait = true,
    this.stagePartsUpright,
    this.stagePartsSideways,
    this.queueSortRewrites = true,
    this.skinId = Skin.defaultId,
    this.queueScrollToCurrent = true,
    this.visualizerEnabled = false,
    this.visualizerStyle = 'bars',
    this.visualizerOnCover = false,
    this.visualizerCoverPosition = 'bottom',
    this.listLooks = const {},
    this.rescanOnOpen = false,
    this.ambienceName = defaultAmbienceName,
    this.youTubeName = defaultYouTubeName,
    this.playHistory = true,
    this.rememberAudiobooks = true,
    this.onlineSuggestions = true,
    this.customSkins = const [],
    this.remoteAutoStart = false,
    this.remoteComputerStart = true,
    this.searchHistory = const [],
    this.lastUpdateCheck = 0,
  });

  final String deviceName;
  final ConnectionMode connectionMode;
  final bool onlineRelayEnabled;
  final String? supabaseUrl;
  final String? supabaseAnonKey;

  /// 0.0–1.0 (displayed as 0–100% in the UI).
  final double defaultVolume;
  final RepeatMode repeatMode;
  final bool shuffleEnabled;
  final bool externalAppControlEnabled;
  final int lastPlayerPort;
  final SongListSize songListSize;

  /// A short vibration on taps (play, skip, picking things).
  final bool hapticsEnabled;

  /// Tint the Controller with a color from the album art.
  final bool accentFromArt;

  /// Look for a newer version on GitHub now and then (about once a day).
  final bool autoUpdateCheck;

  /// Look up lyrics on the internet (sends the song's title and artist to
  /// LRCLIB / lyrics.ovh). Lives on the Player.
  final bool lyricsEnabled;

  /// An update install was started and is waiting for Android's "allow
  /// installs" switch.
  final bool pendingUpdate;

  /// What the app shows when it opens.
  final StartMode startMode;

  /// Lower loud songs to the level in their Replay Gain tags (it can only turn
  /// songs down, never up).
  final ReplayGainMode replayGainMode;

  /// Seconds one song fades into the next (0: off, up to 12).
  final int crossfadeSeconds;

  /// A long silent end of a song is skipped.
  final bool skipSilence;

  /// The experimental studio engine plays the music (read when the app starts).
  final bool studioEngine;


  /// What the sleep timer was set to last.
  final int sleepMinutes;
  final bool sleepFinishSong;

  /// The sleep timer fades the music out over its last half minute.
  final bool sleepFade;

  /// How far the sleep timer's dial goes, in minutes.
  final int sleepMost;

  /// Swiping sideways on Now Playing changes the song.
  final bool swipeNowPlaying;

  /// Turning the phone on its side opens the sideways Now Playing.
  final bool landscapeNowPlaying;

  /// Now Playing takes its colour from the song's cover.
  final bool coverColours;

  /// The app's screens turn with the phone, sideways too (off: they stay upright, as before 1.0.122).
  final bool turnWithPhone;

  /// The full-screen lyrics of Now Playing are the new view (the one of the karaoke screens, with backgrounds) rather than the old one.
  final bool lyricsStage;

  /// The new full-screen lyrics also when the phone is upright (off: upright keeps the old view, with the cover and the title).
  final bool lyricsStagePortrait;

  /// What the full-screen lyrics show, upright and sideways: the names of the parts (see `StagePart`), or null for the usual ones.
  final String? stagePartsUpright;
  final String? stagePartsSideways;

  /// Sorting the queue changes the play order (else only the view).
  final bool queueSortRewrites;

  /// The skin in use (a built-in one or one that was added).
  final String skinId;

  /// Going to the Queue scrolls to the song that is playing (on unless switched
  /// off).
  final bool queueScrollToCurrent;

  /// Moving bars under the cover while music plays.
  final bool visualizerEnabled;

  /// How the visualizer is drawn (a `VisualizerStyle` name).
  final String visualizerStyle;

  /// The visualizer is drawn over the (dimmed) cover instead of under it; the lyrics and the
  /// visualizer then never show together.
  final bool visualizerOnCover;

  /// Where it sits on the cover: `top`, `middle` or `bottom`.
  final String visualizerCoverPosition;

  /// How each kind of song list is drawn (kinds not here use the standard list).
  final Map<String, ListLook> listLooks;

  static const defaultAmbienceName = 'Ambience';

  /// What the layered sounds are called in the menu, on their screen and in the notification.
  final String ambienceName;

  static const defaultYouTubeName = 'Tube-oke';

  /// What the YouTube screen is called in the menu and at the top of its screen.
  final String youTubeName;

  /// Look through the remembered music folders for new songs each time the app opens.
  final bool rescanOnOpen;

  /// Keep a log of each song played (for Insights). On by default; it stays on the phone.
  final bool playHistory;

  /// Audiobooks carry on where they were left, and a list carries on at its audiobook.
  final bool rememberAudiobooks;

  /// Popular and newest tracks on the Online Library home screen.
  final bool onlineSuggestions;

  /// Skins added by pasting their JSON.
  final List<Skin> customSkins;

  /// The look to draw the app with.
  Skin get skin => Skin.byId(skinId, customSkins);

  /// Start remote playback (let other phones control this one) when the app
  /// opens.
  final bool remoteAutoStart;

  /// A connected remote may switch "Play on a computer" on.
  final bool remoteComputerStart;

  /// What was searched for lately, newest first (kept on this phone).
  final List<String> searchHistory;

  /// When that was last done (milliseconds since 1970; 0 = never).
  final int lastUpdateCheck;

  factory AppSettings.fromMap(Map<String, String> m) {
    final name = m[SettingKeys.deviceName]?.trim();
    return AppSettings(
      deviceName: (name == null || name.isEmpty)
          ? AppConstants.defaultDeviceName
          : name,
      connectionMode: ConnectionModeX.parse(m[SettingKeys.connectionMode]),
      onlineRelayEnabled: m[SettingKeys.onlineRelayEnabled] == 'true',
      // What the user entered wins; otherwise this build's own project.
      supabaseUrl: _orDefault(m[SettingKeys.supabaseUrl], OnlineDefaults.supabaseUrl),
      supabaseAnonKey:
          _orDefault(m[SettingKeys.supabaseAnonKey], OnlineDefaults.supabaseAnonKey),
      defaultVolume: (double.tryParse(m[SettingKeys.defaultVolume] ?? '') ??
              AppConstants.defaultVolume)
          .clamp(0.0, 1.0),
      repeatMode: RepeatModeX.parse(m[SettingKeys.repeatMode]),
      shuffleEnabled: m[SettingKeys.shuffleEnabled] == 'true',
      externalAppControlEnabled:
          m[SettingKeys.externalAppControlEnabled] == 'true',
      lastPlayerPort: int.tryParse(m[SettingKeys.lastPlayerPort] ?? '') ??
          AppConstants.defaultPlayerPort,
      songListSize: SongListSize.parse(m[SettingKeys.songListSize]),
      // On unless switched off.
      hapticsEnabled: m[SettingKeys.hapticsEnabled] != 'false',
      accentFromArt: m[SettingKeys.accentFromArt] != 'false',
      autoUpdateCheck: m[SettingKeys.autoUpdateCheck] != 'false',
      lyricsEnabled: m[SettingKeys.lyricsEnabled] != 'false',
      pendingUpdate: m[SettingKeys.pendingUpdate] == 'true',
      startMode: StartModeX.parse(m[SettingKeys.startMode]),
      replayGainMode: ReplayGainModeX.parse(m[SettingKeys.replayGainMode]),
      crossfadeSeconds: (int.tryParse(m[SettingKeys.crossfadeSeconds] ?? '') ?? 0).clamp(0, 12),
      skipSilence: m[SettingKeys.skipSilence] != 'false',
      studioEngine: m[SettingKeys.studioEngine] == 'true',
      sleepMinutes: (int.tryParse(m[SettingKeys.sleepMinutes] ?? '') ?? 30).clamp(1, 720),
      sleepFinishSong: m[SettingKeys.sleepFinishSong] == 'true',
      sleepFade: m[SettingKeys.sleepFade] != 'false',
      sleepMost: (int.tryParse(m[SettingKeys.sleepMost] ?? '') ?? 120).clamp(30, 720),
      swipeNowPlaying: m[SettingKeys.swipeNowPlaying] == 'true',
      landscapeNowPlaying: m[SettingKeys.landscapeNowPlaying] != 'false',
      coverColours: m[SettingKeys.coverColours] != 'false',
      turnWithPhone: m[SettingKeys.turnWithPhone] != 'false',
      lyricsStage: m[SettingKeys.lyricsStage] != 'false',
      lyricsStagePortrait: m[SettingKeys.lyricsStagePortrait] != 'false',
      stagePartsUpright: m[SettingKeys.stagePartsUpright],
      stagePartsSideways: m[SettingKeys.stagePartsSideways],
      queueSortRewrites: m[SettingKeys.queueSortRewrites] != 'false',
      skinId: m[SettingKeys.skinId] ?? Skin.defaultId,
      queueScrollToCurrent: m[SettingKeys.queueScrollToCurrent] != 'false',
      visualizerEnabled: m[SettingKeys.visualizer] == 'true',
      visualizerStyle: m[SettingKeys.visualizerStyle] ?? 'bars',
      visualizerOnCover: m[SettingKeys.visualizerOnCover] == 'true',
      visualizerCoverPosition: m[SettingKeys.visualizerCoverPosition] ?? 'bottom',
      listLooks: decodeListLooks(m[SettingKeys.listLooks]),
      rescanOnOpen: m[SettingKeys.rescanOnOpen] == 'true',
      ambienceName: switch (m[SettingKeys.ambienceName]?.trim()) {
        final n? when n.isNotEmpty => n,
        _ => defaultAmbienceName,
      },
      youTubeName: switch (m[SettingKeys.youTubeName]?.trim()) {
        final n? when n.isNotEmpty => n,
        _ => defaultYouTubeName,
      },
      playHistory: m[SettingKeys.playHistory] != 'false',
      rememberAudiobooks: m[SettingKeys.rememberAudiobooks] != 'false',
      onlineSuggestions: m[SettingKeys.onlineSuggestions] != 'false',
      customSkins: _decodeSkins(m[SettingKeys.customSkins]),
      remoteAutoStart: m[SettingKeys.remoteAutoStart] == 'true',
      remoteComputerStart: m[SettingKeys.remoteComputerStart] != 'false',
      searchHistory: _decodeList(m[SettingKeys.searchHistory]),
      lastUpdateCheck: int.tryParse(m[SettingKeys.lastUpdateCheck] ?? '') ?? 0,
    );
  }
}

String? _orDefault(String? stored, String fallback) {
  final v = stored?.trim();
  if (v != null && v.isNotEmpty) return v;
  return fallback.isEmpty ? null : fallback;
}

/// Drift is the single source of truth for settings.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Stream<AppSettings> watch() => _db.select(_db.settings).watch().map(
        (rows) => AppSettings.fromMap({for (final r in rows) r.key: r.value}),
      );

  Future<AppSettings> load() async {
    final rows = await _db.select(_db.settings).get();
    return AppSettings.fromMap({for (final r in rows) r.key: r.value});
  }

  Future<void> _put(String key, String value) {
    return _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: key,
            value: value,
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> _remove(String key) =>
      (_db.delete(_db.settings)..where((t) => t.key.equals(key))).go();

  /// The Player's online room code, kept between runs so trusted Controllers
  /// can find it again. Null until the first online Player session.
  Future<String?> loadPlayerRoomCode() async {
    final row = await (_db.select(_db.settings)
          ..where((t) => t.key.equals(SettingKeys.playerRoomCode)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> savePlayerRoomCode(String code) =>
      _put(SettingKeys.playerRoomCode, code);

  /// A new room code is made at the next Player start.
  Future<void> clearPlayerRoomCode() => _remove(SettingKeys.playerRoomCode);

  Future<void> setDeviceName(String v) {
    final name = v.trim();
    if (name.isEmpty) return Future.value();
    return _put(SettingKeys.deviceName, name);
  }

  Future<void> setConnectionMode(ConnectionMode v) =>
      _put(SettingKeys.connectionMode, v.name);

  Future<void> setOnlineRelayEnabled(bool v) =>
      _put(SettingKeys.onlineRelayEnabled, v.toString());

  /// Stored only when the user enters a value; blank removes it.
  Future<void> setSupabaseUrl(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty ? _remove(SettingKeys.supabaseUrl) : _put(SettingKeys.supabaseUrl, t);
  }

  /// Stored only when the user enters a value; blank removes it.
  Future<void> setSupabaseAnonKey(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty
        ? _remove(SettingKeys.supabaseAnonKey)
        : _put(SettingKeys.supabaseAnonKey, t);
  }

  Future<void> setDefaultVolume(double v) =>
      _put(SettingKeys.defaultVolume, v.clamp(0.0, 1.0).toString());

  Future<void> setRepeatMode(RepeatMode v) =>
      _put(SettingKeys.repeatMode, v.name);

  Future<void> setShuffleEnabled(bool v) =>
      _put(SettingKeys.shuffleEnabled, v.toString());

  Future<void> setExternalAppControlEnabled(bool v) =>
      _put(SettingKeys.externalAppControlEnabled, v.toString());

  Future<void> setHapticsEnabled(bool v) =>
      _put(SettingKeys.hapticsEnabled, v.toString());

  Future<void> setSearchHistory(List<String> items) =>
      _put(SettingKeys.searchHistory, jsonEncode(items));

  Future<void> setOnlineSuggestions(bool v) => _put(SettingKeys.onlineSuggestions, v.toString());

  Future<void> setVisualizerStyle(String v) => _put(SettingKeys.visualizerStyle, v);

  Future<void> setRememberAudiobooks(bool v) => _put(SettingKeys.rememberAudiobooks, v.toString());

  Future<void> setPlayHistory(bool v) => _put(SettingKeys.playHistory, v.toString());

  Future<void> setRescanOnOpen(bool v) => _put(SettingKeys.rescanOnOpen, v.toString());

  /// Blank (or the usual name) goes back to the usual name.
  Future<void> setAmbienceName(String v) {
    final t = v.trim();
    final name = t.length > 30 ? t.substring(0, 30).trim() : t;
    return name.isEmpty || name == AppSettings.defaultAmbienceName
        ? _remove(SettingKeys.ambienceName)
        : _put(SettingKeys.ambienceName, name);
  }

  /// Blank (or the usual name) goes back to the usual name.
  Future<void> setYouTubeName(String v) {
    final t = v.trim();
    final name = t.length > 30 ? t.substring(0, 30).trim() : t;
    return name.isEmpty || name == AppSettings.defaultYouTubeName
        ? _remove(SettingKeys.youTubeName)
        : _put(SettingKeys.youTubeName, name);
  }

  /// Remembers the look of one kind of list (the standard look is not stored).
  Future<void> setListLook(String kind, ListLook look) async {
    final now = Map<String, ListLook>.of((await load()).listLooks);
    if (look.isStandard) {
      now.remove(kind);
    } else {
      now[kind] = look;
    }
    await _put(SettingKeys.listLooks, encodeListLooks(now));
  }

  Future<void> setVisualizerCoverPosition(String v) => _put(SettingKeys.visualizerCoverPosition, v);

  Future<void> setVisualizerOnCover(bool v) => _put(SettingKeys.visualizerOnCover, v.toString());

  Future<void> setVisualizerEnabled(bool v) => _put(SettingKeys.visualizer, v.toString());

  Future<void> setQueueScrollToCurrent(bool v) =>
      _put(SettingKeys.queueScrollToCurrent, v.toString());

  Future<void> setSkinId(String id) => _put(SettingKeys.skinId, id);

  Future<void> setCustomSkins(List<Skin> skins) => _put(
      SettingKeys.customSkins, jsonEncode([for (final s in skins) s.toJson()]));

  Future<void> setSleepTimerChoice(int minutes, bool finishSong) async {
    await _put(SettingKeys.sleepMinutes, minutes.clamp(1, 720).toString());
    await _put(SettingKeys.sleepFinishSong, finishSong.toString());
  }

  Future<void> setSleepFade(bool fade) => _put(SettingKeys.sleepFade, fade.toString());

  Future<void> setSleepMost(int minutes) => _put(SettingKeys.sleepMost, minutes.clamp(30, 720).toString());

  Future<void> setQueueSortRewrites(bool v) => _put(SettingKeys.queueSortRewrites, v.toString());

  Future<void> setSwipeNowPlaying(bool v) => _put(SettingKeys.swipeNowPlaying, v.toString());
  Future<void> setLandscapeNowPlaying(bool v) => _put(SettingKeys.landscapeNowPlaying, v.toString());
  Future<void> setCoverColours(bool v) => _put(SettingKeys.coverColours, v.toString());
  Future<void> setTurnWithPhone(bool v) => _put(SettingKeys.turnWithPhone, v.toString());
  Future<void> setLyricsStage(bool v) => _put(SettingKeys.lyricsStage, v.toString());
  Future<void> setLyricsStagePortrait(bool v) => _put(SettingKeys.lyricsStagePortrait, v.toString());
  Future<void> setStagePartsUpright(String v) => _put(SettingKeys.stagePartsUpright, v);
  Future<void> setStagePartsSideways(String v) => _put(SettingKeys.stagePartsSideways, v);

  Future<void> setSkipSilence(bool v) => _put(SettingKeys.skipSilence, v.toString());
  Future<void> setStudioEngine(bool v) => _put(SettingKeys.studioEngine, v.toString());

  Future<void> setCrossfadeSeconds(int v) =>
      _put(SettingKeys.crossfadeSeconds, v.clamp(0, 12).toString());

  Future<void> setReplayGainMode(ReplayGainMode v) =>
      _put(SettingKeys.replayGainMode, v.name);

  Future<void> setStartMode(StartMode v) => _put(SettingKeys.startMode, v.name);

  Future<void> setRemoteAutoStart(bool v) =>
      _put(SettingKeys.remoteAutoStart, v.toString());

  Future<void> setRemoteComputerStart(bool v) => _put(SettingKeys.remoteComputerStart, v.toString());

  /// A saved text value by key (for things like the equalizer settings).
  Future<String?> readValue(String key) async {
    final row = await (_db.select(_db.settings)..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> writeValue(String key, String value) => _put(key, value);

  Future<void> removeValue(String key) => _remove(key);

  Future<void> setPendingUpdate(bool v) =>
      _put(SettingKeys.pendingUpdate, v.toString());

  Future<void> setLyricsEnabled(bool v) =>
      _put(SettingKeys.lyricsEnabled, v.toString());

  Future<void> setAutoUpdateCheck(bool v) =>
      _put(SettingKeys.autoUpdateCheck, v.toString());

  Future<void> setLastUpdateCheck(int ms) =>
      _put(SettingKeys.lastUpdateCheck, ms.toString());

  Future<void> setAccentFromArt(bool v) =>
      _put(SettingKeys.accentFromArt, v.toString());

  Future<void> setSongListSize(SongListSize v) =>
      _put(SettingKeys.songListSize, v.name);

  Future<void> setLastPlayerPort(int v) =>
      _put(SettingKeys.lastPlayerPort, v.toString());

  /// Most recently seen paired controllers (empty until pairing exists, Phase 1).
  Stream<List<PairedController>> watchConnectionHistory({int limit = 10}) {
    final q = _db.select(_db.pairedControllers)
      ..orderBy([(t) => OrderingTerm.desc(t.lastSeenAt)])
      ..limit(limit);
    return q.watch();
  }
}
