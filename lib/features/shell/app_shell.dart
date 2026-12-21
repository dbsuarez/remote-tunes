import '../setlists/setlists_screen.dart';
import '../computer/computer_screen.dart';
import '../tv/music_cast.dart';
import '../tv/tv_display_screen.dart';
import '../tv/tv_karaoke_engine.dart';
import 'where_sheet.dart';
import '../music/song_art.dart';
import '../../core/widgets/default_art.dart';
import '../cloud/cloud_upload_flow.dart';
import '../cloud/cloud_library_view.dart';
import '../cloud/cloud_settings_screen.dart';
import '../../core/visualizer_position.dart';
import '../music/group_info_dialog.dart';
import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../update/update_controller.dart';
import '../update/update_widgets.dart';
import '../player/visualizer.dart';
import '../library/cover_picker.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/models/enums.dart';
import '../../core/protocol/protocol.dart';
import '../../core/router/app_router.dart';
import '../../core/song_list_style.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/fade_transitions.dart';
import '../../data/repositories/settings_repository.dart';
import '../../providers/connection_providers.dart';
import '../../providers/library_providers.dart';
import '../../providers/providers.dart';
import '../../providers/shell_providers.dart';
import '../ambience/ambience_screen.dart';
import '../youtube/youtube_player.dart' show YtRequest;
import '../youtube/youtube_screen.dart';
import '../karaoke/song_kinds.dart' show LibrarySong;
import '../karaoke/karaoke_library.dart';
import '../karaoke/party_admin.dart';
import '../karaoke/party_stage.dart' show PartyStageScreen;
import '../controller/controller_client.dart';
import '../controller/remote_session.dart';
import '../group/group_card.dart';
import '../library/import_actions.dart';
import 'app_drawer.dart';
import 'launcher_shortcuts.dart';
import 'open_with.dart';
import '../player/player_screen.dart' show showPairingDialog;
import '../music/folder_tree.dart';
import '../music/library_search.dart';
import '../music/local_song_actions.dart';
import '../music/music_browser.dart';
import '../music/music_source.dart';
import '../music/now_playing_view.dart';
import '../music/queue_view.dart';
import '../music/url_player_view.dart';
import '../online_library/online_history_source.dart';
import '../online_library/online_library_view.dart';
import '../player/local_now_playing.dart';
import '../player/player_core.dart';
import '../music/local_music_source.dart';
import '../controller/controller_views.dart' show ExternalModeSwitch;
import '../../core/app_orientation.dart';

/// The music player: Now Playing, Library, Search and Queue, with a mini player
/// under every tab but the first. It plays this phone's own music, or (after
/// "Control another phone") another phone's player: the same screens either way.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  int _tab = 0;

  /// Changes every time the Queue tab is opened (so it can scroll to the song
  /// playing).
  int _queueToken = 0;

  /// Asks Now Playing to show the lyrics (the menu's Lyrics shortcut).
  final ValueNotifier<int> _lyricsRequests = ValueNotifier(0);

  /// Changes to reopen the Library (the menu's Playlists shortcut).
  int _libraryNonce = 0;
  bool _libraryOnPlaylists = false;
  bool _libraryOnAudiobooks = false;

  /// What the tabs show now (null until the player is ready).
  _Active? _shown;

  /// A library page asked for by a shortcut before the player was ready.
  String? _wanted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // The admin's Karaoke only: the party is what opens.
      await PartyAdmin.load();
      if (!mounted) return;
      if (PartyAdmin.kiosk) _openShortcut(shortcutPartyIcon);
      // The default cover and artist pictures are decoded now, so lists do not flash as they appear.
      unawaited(DefaultArt.precache(context));
      final settings = await ref.read(settingsRepositoryProvider).load();
      if (!mounted) return;
      final shortcuts = ref.read(launcherShortcutsProvider);
      unawaited(shortcuts.listen(_openShortcut).then((_) => shortcuts.set(settings.ambienceName)));
      unawaited(ref.read(openWithProvider).listen(_playOpened));
      if (settings.remoteAutoStart) {
        ref.read(remotePlaybackProvider.notifier).state = true;
      }
      if (settings.startMode == StartMode.lastPlayer) unawaited(_reconnectLastPlayer());
      if (settings.rescanOnOpen && !settings.remoteAutoStart) unawaited(_rescanQuietly());
      unawaited(_repairBorrowedArt());
      // Which songs are audiobooks (so they remember where they were left).
      unawaited(ref.read(playerCoreProvider.future).then((c) => c.audiobooks?.load()).catchError((Object _) {}));
      // Android 13+ needs permission to show the media notification. Playback
      // works without it, so a "no" is fine.
      try {
        await ref.read(permissionsProvider).ensureNotifications();
      } catch (_) {}
    });
  }

  /// The TV the music is linked to, for karaoke.
  TvKaraokeEngine? _linkedTv() {
    final core = ref.read(playerCoreProvider).valueOrNull;
    return core == null ? null : ref.read(musicCastProvider(core)).karaokeEngine();
  }

  /// Another app opened an audio file with RemoteTunes: it plays on this phone, once, not added to the
  /// library.
  Future<void> _playOpened(String path) async {
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.popUntil((route) => route.settings is Page || route.isFirst);
    GoRouter.maybeOf(context)?.go(AppRoutes.home);
    ref.read(controlRemoteProvider.notifier).state = false;
    setState(() => _tab = 0);
    // A karaoke file (.kar, .mid, .midi) goes to Karaoke, not to the music player.
    if (isKaraokeFile(path)) {
      await navigator.push(MaterialPageRoute<void>(
        builder: (_) => KaraokeLibraryScreen(
          openPath: path,
          linkedTv: _linkedTv,
          beforePlaying: () async => (await ref.read(playerCoreProvider.future)).engine.pause(),
        ),
      ));
      return;
    }
    try {
      final core = await ref.read(playerCoreProvider.future);
      final song = await openedSong(path, ref.read(metadataExtractorProvider));
      await core.engine.playSongs([song]);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("That file couldn't be played. ${friendlyError(e)}")));
    }
  }

  /// The app was opened, or brought back, by holding its icon on the home screen.
  void _openShortcut(String type) {
    if (!mounted) return;
    // A party on show stays: the app only comes forward (closing the pages would end it without the recap).
    if (PartyStageScreen.showing > 0 || _partyGoing) return;
    // Karaoke only (the admin): every icon and shortcut leads to the party.
    if (PartyAdmin.kiosk) type = shortcutPartyIcon;
    if (type == shortcutPartyIcon && !_cover) setState(() => _cover = true);
    final asked = ++_shortcutsAsked;
    // On its way at once, not a frame later: Android can tell the Party icon twice while the app runs, and the second one
    // opened a second party under the first (two servers, the guests on the one that could not be seen).
    final party = type == shortcutPartyIcon;
    if (party) _partyGoing = true;
    // Back to the main screen first, whatever was open.
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.popUntil((route) => route.settings is Page || route.isFirst);
    GoRouter.maybeOf(context)?.go(AppRoutes.home);
    if (type == shortcutPlayer) {
      setState(() => _tab = 0);
    } else if (type == shortcutAudiobooks) {
      setState(() {
        _tab = 1;
        _libraryOnPlaylists = false;
        _libraryOnAudiobooks = true;
        _libraryNonce++;
      });
    } else if (type == shortcutCloud || type == shortcutOnline) {
      setState(() {
        _tab = 1;
        _wanted = type;
      });
    } else if (type == shortcutAmbience || type == shortcutKaraoke || type == shortcutAmbienceIcon || type == shortcutPartyIcon) {
      // The Party and Ambience icons are apps of their own to the owner: when their screen is left, so is RemoteTunes
      // (not when another icon or shortcut has been used since).
      void leave() {
        if (mounted && asked == _shortcutsAsked) unawaited(leaveTheApp());
      }

      // After the pages above are gone, or this one would leave with them.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // Only the newest icon acts.
        if (asked != _shortcutsAsked) {
          if (party) _partyGoing = false;
          return;
        }
        final page = switch (type) {
          shortcutAmbience || shortcutAmbienceIcon => const AmbienceScreen(),
          shortcutPartyIcon => _karaoke(alwaysParty: true, afterParty: leave),
          _ => _karaoke(),
        };
        try {
          await navigator.push(MaterialPageRoute<void>(builder: (_) => page));
        } finally {
          if (party) _partyGoing = false;
          _uncover();
        }
        // Karaoke only: leaving the karaoke screens (even before the party opened) leaves the app.
        if (type == shortcutAmbienceIcon || (party && PartyAdmin.kiosk)) leave();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  /// The party opened by its icon (or by Karaoke only) is on its way or open: a second one is not opened.
  bool _partyGoing = false;

  /// Started by the Party icon, or kept to karaoke: the player is covered until the party is up, so it does not flash first.
  late bool _cover = startedFor == shortcutPartyIcon || PartyAdmin.kiosk;
  Timer? _coverTimer;

  void _uncover() {
    _coverTimer?.cancel();
    _coverTimer = null;
    if (_cover && mounted) setState(() => _cover = false);
  }

  /// Karaoke only: coming back to the app (a notification, the recent apps, an icon) finds the party.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && PartyAdmin.kiosk && PartyStageScreen.showing == 0 && !_partyGoing) _openShortcut(shortcutPartyIcon);
  }

  /// Counts the icons and shortcuts used, so only the newest one may leave the app.
  int _shortcutsAsked = 0;

  /// Karaoke, as the menu opens it.
  Widget _karaoke({bool alwaysParty = false, VoidCallback? afterParty, List<String> startQueue = const []}) => KaraokeLibraryScreen(
        startInParty: true,
        alwaysParty: alwaysParty,
        afterParty: afterParty,
        startQueue: startQueue,
        linkedTv: _linkedTv,
        // The music stops when a song is opened: the two do not play over each other.
        beforePlaying: () async => (await ref.read(playerCoreProvider.future)).engine.pause(),
        // The Library's songs and the Tube-oke videos are in the karaoke list too (its MP3 and Videos choices).
        librarySongs: _librarySongs,
        playMusic: (ids, start) async {
          final core = await ref.read(playerCoreProvider.future);
          await LocalMusicSource(core.library, core.engine).playSongs(ids, startSongId: start);
        },
        // The party's MP3s: a Library song's file and words, and a file's words looked up and kept as the Library's are.
        partyMusic: (
          file: (id) async => (await ref.read(playerCoreProvider.future)).library.audioFileFor(id),
          words: (id) async => (await ref.read(playerCoreProvider.future)).library.lyrics(id),
          find: (title, artist) => ref.read(lyricsServiceProvider).forTrack(title: title, artist: artist),
          // (The Replay Gain from its tag or from the Library's measuring: even loudness at the party uses it.)
          gain: (id) async => (await ref.read(libraryRepositoryProvider).songById(id))?.replayGainDb,
        ),
        openVideos: (context, ids, start) => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => YouTubeScreen(
            name: ref.read(settingsProvider).valueOrNull?.youTubeName ?? AppSettings.defaultYouTubeName,
            // (From the one tapped on: YouTube's player takes 200 at most.)
            startWith: YtRequest(videos: ids.skip(start.clamp(0, ids.length)).take(200).toList()),
            beforePlaying: () async => (await ref.read(playerCoreProvider.future)).engine.pause(),
          ),
        )),
      );

  /// Every song of the Library (read a page at a time), kept for the run: read again only when the Library's count changed.
  Future<List<LibrarySong>> _librarySongs() async {
    final core = await ref.read(playerCoreProvider.future);
    final source = LocalMusicSource(core.library, core.engine);
    final total = (await source.songs(offset: 0, limit: 1)).total;
    final kept = _keptLibrary;
    if (kept != null && kept.total == total) return kept.songs;
    final all = <LibrarySong>[];
    for (var offset = 0;; offset += 2000) {
      final page = await source.songs(offset: offset, limit: 2000);
      all.addAll([for (final s in page.items) if (s.available && !s.audiobook) (id: s.id, title: s.title, artist: s.artist)]);
      if (page.items.length < 2000 || offset + 2000 >= page.total) break;
    }
    _keptLibrary = (total: total, songs: all);
    return all;
  }

  /// (The shell lasts the whole run.)
  ({int total, List<LibrarySong> songs})? _keptLibrary;

  /// Opens the Cloud or Online Library asked for, once the pages above are gone and the player is
  /// ready.
  void _openWanted() {
    final wanted = _wanted;
    final shown = _shown;
    if (!mounted || wanted == null || shown == null) return;
    _wanted = null;
    final title = wanted == shortcutCloud ? 'Cloud Library' : 'Online Library';
    final extra = shown.extraCategories.where((e) => e.title == title).firstOrNull;
    if (extra != null) openLibraryExtra(Navigator.of(context, rootNavigator: true), extra);
  }

  /// Once, after the update that stopped songs with no album sharing a cover: takes the borrowed
  /// pictures off the songs already in the library. Tried again next time if it fails.
  Future<void> _repairBorrowedArt() async {
    const done = 'repair.borrowedArt';
    try {
      final settings = ref.read(settingsRepositoryProvider);
      if (await settings.readValue(done) != null || !mounted) return;
      final service = await ref.read(importServiceProvider.future);
      final changed = await service.repairBorrowedArt();
      await settings.writeValue(done, '1');
      if (changed > 0) SongArt.forgetAll();
    } catch (_) {
      // Nothing is lost by waiting.
    }
  }

  /// Looks for new songs in the music folders when the app opens (if the setting is on).
  Future<void> _rescanQuietly() async {
    final message = await quietRescan(ref);
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens the connection to the Player used last, without pairing again.
  Future<void> _reconnectLastPlayer() async {
    try {
      final trusted = await ref.read(trustedPlayersStoreProvider).load();
      if (trusted.isEmpty || !mounted) return;
      final client = ref.read(controllerClientProvider);
      if (client.current.status != ControllerStatus.disconnected) return;
      final settings = ref.read(settingsProvider).valueOrNull ?? const AppSettings();
      ref.read(controlRemoteProvider.notifier).state = true;
      client.resumeTrusted(
        player: trusted.first,
        deviceName: settings.deviceName,
        mode: settings.connectionMode,
      );
    } catch (_) {
      // Stays on this phone's music.
    }
  }

  void _openSource() => showSourceSheet(context, ref);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _coverTimer?.cancel();
    _lyricsRequests.dispose();
    super.dispose();
  }

  bool _pairingOpen = false;

  @override
  Widget build(BuildContext context) {
    final shell = _shell(context);
    if (!_cover) return shell;
    // Never for ever: should the party not come (no karaoke screen opened), the player shows after a while.
    _coverTimer ??= Timer(const Duration(seconds: 10), () {
      if (!_partyGoing) _uncover();
    });
    return Stack(fit: StackFit.expand, children: [shell, const PartyOpeningCover()]);
  }

  Widget _shell(BuildContext context) {
    // While remote playback is on, the Player server is kept alive.
    if (ref.watch(remotePlaybackProvider)) ref.watch(playerHostProvider);

    // The shortcut to Ambience carries its name.
    ref.listen(settingsProvider.select((s) => s.valueOrNull?.ambienceName), (before, name) {
      if (before != null && name != null && before != name) {
        unawaited(ref.read(launcherShortcutsProvider).set(name));
      }
    });

    // Another phone asks to pair: show it over whatever is open.
    ref.listen(playerServerStateProvider, (prev, next) {
      final pending = next.valueOrNull?.pending;
      if (pending != null && !_pairingOpen) {
        _pairingOpen = true;
        showPairingDialog(context).whenComplete(() => _pairingOpen = false);
      }
    });

    final wantRemote = ref.watch(controlRemoteProvider);
    final client = ref.watch(controllerClientProvider);
    final conn = ref.watch(controllerStateProvider).valueOrNull ?? client.current;
    final remoteLive = conn.status == ControllerStatus.connected ||
        conn.status == ControllerStatus.reconnecting;
    final remote = wantRemote && remoteLive;

    // Controlling a phone that went away: back to this phone's own music.
    if (wantRemote && !remoteLive && conn.status == ControllerStatus.disconnected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref.read(controlRemoteProvider) &&
            ref.read(controllerClientProvider).current.status == ControllerStatus.disconnected) {
          ref.read(controlRemoteProvider.notifier).state = false;
        }
      });
    }

    final settings = ref.watch(settingsProvider).valueOrNull;
    // The screens turn with the phone, or stay upright (the setting).
    if (settings != null) AppOrientation.setFollowPhone(settings.turnWithPhone);
    final nowPlayingOptions = NowPlayingOptions(
      swipeSongs: settings?.swipeNowPlaying ?? false,
      coverColours: settings?.coverColours ?? true,
      coverFile: (path) => FileImage(File(path)),
      landscape: settings?.landscapeNowPlaying ?? true,
      lyricsStage: settings?.lyricsStage ?? true,
      lyricsStagePortrait: settings?.lyricsStagePortrait ?? false,
      visualizerOnCover: settings?.visualizerOnCover ?? false,
      visualizerPosition: VisualizerCoverPosition.parse(settings?.visualizerCoverPosition).alignment,
    );
    final _Active? active;
    if (remote) {
      active = _Active.remote(ref, client, conn,
          goLibrary: () => setState(() => _tab = 1),
          lyricsRequests: _lyricsRequests,
          options: nowPlayingOptions,
          suggestions: ref.watch(settingsProvider).valueOrNull?.onlineSuggestions ?? true);
    } else {
      final core = ref.watch(playerCoreProvider);
      active = core.valueOrNull == null
          ? null
          : _Active.local(ref, core.value!,
              goLibrary: () => setState(() => _tab = 1),
              lyricsRequests: _lyricsRequests,
              visualizer: ref.watch(settingsProvider).valueOrNull?.visualizerEnabled ?? false,
              options: nowPlayingOptions,
              suggestions: ref.watch(settingsProvider).valueOrNull?.onlineSuggestions ?? true);
    }

    _shown = active;
    // The song playing now is marked in every list of songs (on its picture).
    final playingNow = active?.playback.songId;
    if (SongArt.playing.value != playingNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) => SongArt.playing.value = playingNow);
    }
    if (_wanted != null && active != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openWanted());
    }

    final size = ref.watch(songListSizeProvider);
    final title = remote ? (conn.playerName ?? 'Player') : 'RemoteTunes';

    // On its side the screen is low and wide: the tabs go to a rail at the side.
    final view = MediaQuery.sizeOf(context);
    final sideways = view.width > view.height && view.width >= 600;
    return Scaffold(
      // The menu opens with its button only: a swipe in from the left edge opens the
      // Library on Now Playing.
      drawerEnableOpenDragGesture: false,
      drawer: AppDrawer(
        version: ref.watch(installedAppProvider).valueOrNull?.label,
        updateAvailable: ref.watch(updateProvider).status == UpdateStatus.available,
        showEqualizer: !remote,
        onNowPlaying: () => setState(() => _tab = 0),
        onLyrics: () {
          setState(() => _tab = 0);
          // After the page has switched, so the lyrics button is there to answer.
          WidgetsBinding.instance.addPostFrameCallback((_) => _lyricsRequests.value++);
        },
        onLibrary: () => setState(() {
          _tab = 1;
          _libraryOnPlaylists = false;
          _libraryOnAudiobooks = false;
          _libraryNonce++;
        }),
        onPlaylists: () => setState(() {
          _tab = 1;
          _libraryOnPlaylists = true;
          _libraryOnAudiobooks = false;
          _libraryNonce++;
        }),
        onSearch: () => setState(() => _tab = 2),
        onQueue: () => setState(() {
          _tab = 3;
          _queueToken++;
        }),
        onEqualizer: () => context.push(AppRoutes.equalizer),
        onRemotePlayback: () => context.push(AppRoutes.remotePlayback),
        onSettings: () => context.push(AppRoutes.settings),
        onChangelog: () => context.push(AppRoutes.changelog),
        onHelp: () => context.push(AppRoutes.help),
        onSkins: () => context.push(AppRoutes.skins),
        onInsights: remote ? null : () => context.push(AppRoutes.insights),
        ambienceName: ref.watch(settingsProvider).valueOrNull?.ambienceName ?? AppSettings.defaultAmbienceName,
        youTubeName: ref.watch(settingsProvider).valueOrNull?.youTubeName ?? AppSettings.defaultYouTubeName,
        onAmbience: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => AmbienceScreen(remote: remote)),
        ),
        onYouTube: remote
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => YouTubeScreen(
                      name: ref.read(settingsProvider).valueOrNull?.youTubeName ?? AppSettings.defaultYouTubeName,
                      beforePlaying: () async => (await ref.read(playerCoreProvider.future)).engine.pause(),
                      sendToTv: (name, ids) async {
                        final core = await ref.read(playerCoreProvider.future);
                        return ref.read(musicCastProvider(core)).sendYt(name, ids);
                      }),
                )),
        onComputer: remote
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ComputerScreen())),
        onTvScreen: remote
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TvDisplayScreen(name: 'RemoteTunes (this phone)'))),
        onKaraoke: remote
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _karaoke())),
      ),
      appBar: AppBar(
        titleSpacing: 12,
        title: _SourceChip(
          remote: remote,
          reconnecting: conn.status == ControllerStatus.reconnecting && remote,
          name: title,
          remotePlaybackOn: ref.watch(remotePlaybackProvider),
          onTap: _openSource,
          onComputer: ref.watch(computerShareProvider.select((s) => s.following)),
          cast: switch (ref.watch(playerCoreProvider).valueOrNull) {
            final core? => ref.watch(musicCastProvider(core)),
            null => null,
          },
        ),
        actions: [
          if (!remote && _tab == 1)
            PopupMenuButton<String>(
              tooltip: 'Add music',
              icon: const Icon(Icons.library_add_rounded),
              onSelected: (v) {
                if (v == 'files') pickAndImportFiles(context, ref);
                if (v == 'folder') pickAndImportFolder(context, ref);
                if (v == 'rescan') rescanMusicFolders(context, ref);
                if (v == 'books') pickAndImportAudiobookFolder(context, ref);
                if (v == 'rescan-books') rescanMusicFolders(context, ref, audiobooks: true);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rescan', child: Text('Rescan music folders')),
                PopupMenuItem(value: 'folder', child: Text('Add folder')),
                PopupMenuItem(value: 'files', child: Text('Add songs')),
                PopupMenuItem(value: 'books', child: Text('Add audiobook folder')),
                PopupMenuItem(value: 'rescan-books', child: Text('Rescan audiobook folders')),
              ],
            ),
          if (!remote)
            IconButton(
              tooltip: 'Equalizer',
              icon: const Icon(Icons.equalizer_rounded),
              onPressed: () => context.push(AppRoutes.equalizer),
            ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_rounded),
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      body: SafeArea(
        child: active == null
            ? const Center(child: CircularProgressIndicator())
            : _withRail(sideways, Column(
                children: [
                  // A card appears when a newer version is out (it also does the quiet
                  // check, about once a day).
                  const UpdateBanner(),
                  Expanded(
                    child: FadeOnChange(
                    token: _tab,
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        active.nowPlaying(),
                        _LibraryTab(
                          key: ValueKey('library-$_libraryNonce'),
                          active: active,
                          size: size,
                          startOnPlaylists: _libraryOnPlaylists,
                          startOnAudiobooks: _libraryOnAudiobooks,
                          onSearch: () => setState(() => _tab = 2),
                        ),
                        LibrarySearchScreen(source: active.source, size: size, embedded: true),
                        QueueView(
                          source: active.source,
                          revision: active.playback.queueRevision,
                          currentIndex:
                              active.playback.queueLength > 0 ? active.playback.queueIndex : -1,
                          shuffle: active.playback.shuffleEnabled,
                          repeat: active.playback.repeatMode,
                          enabled: active.enabled,
                          scrollToCurrent:
                              ref.watch(settingsProvider).valueOrNull?.queueScrollToCurrent ?? true,
                          scrollToken: _queueToken,
                          sortRewrites: ref.watch(settingsProvider).valueOrNull?.queueSortRewrites ?? true,
                          onOpenLibrary: () => setState(() => _tab = 1),
                        ),
                      ],
                    ),
                    ),
                  ),
                  if (_tab != 0) _MiniPlayer(active: active, onOpen: () => setState(() => _tab = 0)),
                ],
              )),
      ),
      // Sideways the tabs are a rail at the side (see [_withRail]): the height is kept for the page.
      bottomNavigationBar: sideways
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _goTab,
              destinations: [
                for (final t in _tabs) NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selected), label: t.label),
              ],
            ),
    );
  }

  static const _tabs = [
    (icon: Icons.play_circle_outline_rounded, selected: Icons.play_circle_rounded, label: 'Now Playing'),
    (icon: Icons.library_music_outlined, selected: Icons.library_music_rounded, label: 'Library'),
    (icon: Icons.search_rounded, selected: Icons.search_rounded, label: 'Search'),
    (icon: Icons.queue_music_outlined, selected: Icons.queue_music_rounded, label: 'Queue'),
  ];

  void _goTab(int i) {
    Haptics.selection();
    setState(() {
      _tab = i;
      if (i == 3) _queueToken++;
    });
  }

  /// Sideways (a phone on its side, a tablet): the tabs at the left as a rail, the page beside them.
  /// The page, with the tab rail on its left when sideways. The page keeps its place in the tree either way (the same
  /// Row, the same key), so turning the phone does not build it afresh: lists keep their place, and Now Playing remembers
  /// the sideways player it opened, to close it when the phone stands up.
  Widget _withRail(bool sideways, Widget page) {
    return Row(
      children: [
        if (sideways)
          LayoutBuilder(
            key: const ValueKey('rail-box'),
            // A low screen (a phone on its side) shows only the chosen tab's name, so the four fit.
            builder: (context, box) => NavigationRail(
              key: const Key('shell-rail'),
              selectedIndex: _tab,
              onDestinationSelected: _goTab,
              labelType: box.maxHeight >= 380 ? NavigationRailLabelType.all : NavigationRailLabelType.selected,
              groupAlignment: 0,
              destinations: [
                for (final t in _tabs) NavigationRailDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selected), label: Text(t.label)),
              ],
            ),
          ),
        if (sideways) const VerticalDivider(key: ValueKey('rail-line'), width: 1),
        Expanded(key: const ValueKey('page'), child: page),
      ],
    );
  }
}

/// What the player is showing right now: this phone's music, or a remote
/// Player's, with the same few things the tabs need.
class _Active {
  _Active({
    required this.playback,
    required this.source,
    required this.enabled,
    required this.nowPlaying,
    required this.toggle,
    required this.next,
    required this.previous,
    required this.extraCategories,
  });

  final PlaybackState playback;
  final MusicSource source;
  final bool enabled;
  final Widget Function() nowPlaying;
  final Future<void> Function() toggle;
  final Future<void> Function() next;
  final Future<void> Function() previous;
  final List<LibraryExtra> extraCategories;

  factory _Active.remote(
    WidgetRef ref,
    ControllerClient client,
    ControllerClientState conn, {
    required VoidCallback goLibrary,
    Listenable? lyricsRequests,
    NowPlayingOptions options = const NowPlayingOptions(),
    bool suggestions = true,
  }) {
    final session = RemoteSession(client: client, connection: conn);
    final enabled = conn.isConnected;
    final p = conn.playback;
    return _Active(
      playback: p,
      source: session.source,
      enabled: enabled,
      toggle: session.toggle,
      next: session.next,
      previous: session.previous,
      nowPlaying: () => Builder(
        builder: (context) => NowPlayingView(
          session: session,
          // Only offered when the Player turned External App Control on.
          header: p.externalEnabled
              ? ExternalModeSwitch(
                  external: p.isExternal,
                  enabled: enabled,
                  onChanged: (mode) async {
                    try {
                      await client.setControlMode(mode);
                    } on ControllerException catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    }
                  },
                )
              : null,
          // This phone can play the same song, in sync.
          extras: GroupCard(enabled: enabled),
          options: options,
          onOpenLibrary: goLibrary,
          lyricsRequests: lyricsRequests,
        ),
      ),
      extraCategories: [
        LibraryExtra(
          title: 'Online Library',
          icon: Icons.public_rounded,
          color: RtColors.violet,
          builder: (_) => OnlineLibraryView(
            shuffleOn: () => client.current.playback.shuffleEnabled,
            suggestions: suggestions,
            enabled: enabled,
            history: ClientHistorySource(client),
            // The Player streams the track itself: only the link and the title
            // go to it.
            onTrack: (t, {required queue}) => client.playUrl(
              t.audioUrl,
              title: t.title,
              artist: t.artist,
              album: t.album,
              licenseUrl: t.licenseUrl,
              imageUrl: t.imageUrl,
              queue: queue,
            ),
          ),
        ),
        LibraryExtra(
          title: 'Folder tree',
          icon: Icons.account_tree_rounded,
          color: const Color(0xFF90A4AE),
          builder: (_) => FolderTreeView(source: session.source),
        ),
        LibraryExtra(
          title: 'Play a link',
          icon: Icons.link_rounded,
          color: const Color(0xFF4FC3F7),
          builder: (_) => UrlPlayerView(
            enabled: enabled,
            target: 'the Player',
            initialUrl: AppConstants.sampleAudioUrl,
            onPlay: (url, title) => client.playUrl(url, title: title),
          ),
        ),
        LibraryExtra(
          title: 'Cloud Library',
          icon: Icons.cloud_rounded,
          color: const Color(0xFF64B5F6),
          builder: (ctx) => CloudLibraryView(
            shuffleOn: () => client.current.playback.shuffleEnabled,
            enabled: enabled,
            onOpenSettings: () => Navigator.of(ctx).push(
              MaterialPageRoute<void>(builder: (_) => const CloudSettingsScreen()),
            ),
            // The Player streams the song itself: only its link and details go to it.
            onTrack: (s, url, image, {required queue}) => client.playUrl(
              url,
              title: s.title,
              artist: s.artist,
              album: s.album,
              imageUrl: image,
              queue: queue,
            ),
          ),
        ),
      ],
    );
  }

  factory _Active.local(WidgetRef ref, PlayerCore core,
      {required VoidCallback goLibrary,
      Listenable? lyricsRequests,
      bool visualizer = false,
      NowPlayingOptions options = const NowPlayingOptions(),
      bool suggestions = true}) {
    final playback = ref.watch(playerPlaybackProvider).valueOrNull ?? core.engine.state;
    final source = LocalMusicSource(core.library, core.engine);
    return _Active(
      playback: playback,
      source: source,
      enabled: true,
      toggle: core.engine.toggle,
      next: core.engine.next,
      previous: core.engine.previous,
      nowPlaying: () => LocalNowPlaying(
        engine: core.engine,
        library: core.library,
        sleepTimer: core.sleepTimer,
        onOpenLibrary: goLibrary,
        lyricsRequests: lyricsRequests,
        options: options,
        cast: ref.watch(musicCastProvider(core)),
        // Shows or hides the visualizer without going to Settings.
        visualizerOn: visualizer,
        onVisualizer: (context) => switchVisualizer(context, ref.read(settingsRepositoryProvider), !visualizer),
        visualizer: visualizer
            ? (playing) => VisualizerStrip(
                  isPlaying: playing,
                  style: VisualizerStyle.byName(
                      ref.read(settingsProvider).valueOrNull?.visualizerStyle),
                  // A tap moves to the next style (and it is remembered).
                  onCycle: () {
                    final now = VisualizerStyle.byName(
                        ref.read(settingsProvider).valueOrNull?.visualizerStyle);
                    ref.read(settingsRepositoryProvider).setVisualizerStyle(now.next.name);
                  },
                )
            : null,
      ),
      extraCategories: [
        LibraryExtra(
          title: 'Online Library',
          icon: Icons.public_rounded,
          color: RtColors.violet,
          builder: (_) => OnlineLibraryView(
            shuffleOn: () => core.engine.state.shuffleEnabled,
            suggestions: suggestions,
            onTrack: (t, {required queue}) async {
              if (queue) {
                await core.engine.enqueueUrl(t.audioUrl,
                    title: t.title,
                    artist: t.artist,
                    album: t.album,
                    licenseUrl: t.licenseUrl,
                    imageUrl: t.imageUrl);
              } else {
                await core.engine.playUrl(t.audioUrl,
                    title: t.title,
                    artist: t.artist,
                    album: t.album,
                    licenseUrl: t.licenseUrl,
                    imageUrl: t.imageUrl);
              }
            },
          ),
        ),
        LibraryExtra(
          title: 'Folder tree',
          icon: Icons.account_tree_rounded,
          color: const Color(0xFF90A4AE),
          builder: (_) => FolderTreeView(source: source),
        ),
        LibraryExtra(
          title: 'Play a link',
          icon: Icons.link_rounded,
          color: const Color(0xFF4FC3F7),
          builder: (_) => UrlPlayerView(
            target: 'this phone',
            initialUrl: AppConstants.sampleAudioUrl,
            onPlay: (url, title) => core.engine.playUrl(url, title: title),
          ),
        ),
        LibraryExtra(
          title: 'Cloud Library',
          icon: Icons.cloud_rounded,
          color: const Color(0xFF64B5F6),
          builder: (ctx) => CloudLibraryView(
            shuffleOn: () => core.engine.state.shuffleEnabled,
            onOpenSettings: () => Navigator.of(ctx).push(
              MaterialPageRoute<void>(builder: (_) => const CloudSettingsScreen()),
            ),
            onTrack: (s, url, image, {required queue}) async {
              if (queue) {
                await core.engine.enqueueUrl(url, title: s.title, artist: s.artist, album: s.album, imageUrl: image);
              } else {
                await core.engine.playUrl(url, title: s.title, artist: s.artist, album: s.album, imageUrl: image);
              }
            },
          ),
        ),
      ],
    );
  }
}

class _LibraryTab extends ConsumerWidget {
  const _LibraryTab({
    super.key,
    required this.active,
    required this.size,
    required this.onSearch,
    this.startOnPlaylists = false,
    this.startOnAudiobooks = false,
  });

  final bool startOnPlaylists;
  final bool startOnAudiobooks;
  final _Active active;
  final SongListSize size;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = active.source is LocalMusicSource;
    return MusicBrowser(
      source: active.source,
      size: size,
      enabled: active.enabled,
      homeList: true,
      startOnPlaylists: startOnPlaylists,
      startOnAudiobooks: startOnAudiobooks,
      onSearch: onSearch,
      // Setlists made from this phone's own library: Warm Up, Chill Session, New to You.
      onMakeList: local ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SetlistsScreen(karaoke: false))) : null,
      extraCategories: active.extraCategories,
      emptyMessage: local
          ? 'Your library is empty.\nAdd a folder of music, or single songs with the + button at the top.'
          : "The Player's library is empty.\nOn the Player, add songs or a folder.",
      emptyAction: local ? (label: 'Add a folder', icon: Icons.create_new_folder_rounded, onPressed: () => pickAndImportFolder(context, ref)) : null,
      // Only on this phone's own library.
      onRemoveSong: local
          ? (song) async {
              final service = await ref.read(importServiceProvider.future);
              await service.removeSong(song.id);
            }
          : null,
      canWriteTags: local,
      onEditSongs: local ? (context, ids) => editSelectedSongs(context, ref, ids) : null,
      songLookup: local ? ref.read(songLookupProvider) : null,
      pickCover: local ? ref.read(coverPickerProvider) : null,
      locationOf: local ? (id) async => (await ref.read(libraryRepositoryProvider).songById(id))?.filePath : null,
      onUploadToCloud: local ? (ctx, ids) => uploadSongsToCloud(ctx, ref, ids) : null,
      listMemory: local ? ref.watch(playerCoreProvider).valueOrNull?.audiobooks : null,
      onSetAudiobook: local
          ? (ids, book) async {
              final core = await ref.read(playerCoreProvider.future);
              await core.audiobooks?.mark(ids, book);
            }
          : null,
      looks: ref.watch(settingsProvider).valueOrNull?.listLooks ?? const {},
      onLook: local
          ? (kind, look) => ref.read(settingsRepositoryProvider).setListLook(kind, look)
          : null,
      onEditSong: local
          ? (song, e) => saveSongInfo(ProviderScope.containerOf(context, listen: false), song.id, e)
          : null,
    );
  }
}

/// Title, previous / play-pause / next and a thin progress line, shown under
/// every tab except Now Playing.
class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.active, required this.onOpen});

  final _Active active;
  final VoidCallback onOpen;

  Future<void> _run(BuildContext context, Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = active.playback;
    final progress = p.durationSeconds > 0
        ? (p.positionSeconds / p.durationSeconds).clamp(0.0, 1.0)
        : 0.0;
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.hasTrack ? p.title : 'Nothing playing',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(color: theme.colorScheme.primary)),
                        if (p.artist.isNotEmpty)
                          Text(p.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Previous',
                    onPressed: active.enabled && p.canSkip
                        ? () => _run(context, active.previous)
                        : null,
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  IconButton(
                    tooltip: p.isPlaying ? 'Pause' : 'Play',
                    onPressed: active.enabled ? () => _run(context, active.toggle) : null,
                    icon: Icon(p.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    onPressed: active.enabled && p.canSkip
                        ? () => _run(context, active.next)
                        : null,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
            ),
          ),
          LinearProgressIndicator(value: progress, minHeight: 2),
        ],
      ),
    );
  }
}

/// At the top: an icon for where the music plays (with the other phone's name while controlling one).
/// Tap to change.
class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.remote,
    required this.reconnecting,
    required this.name,
    required this.remotePlaybackOn,
    required this.onTap,
    required this.onComputer,
    this.cast,
  });

  /// A computer is playing this phone's music.
  final bool onComputer;
  final MusicCast? cast;

  final bool remote;
  final bool reconnecting;
  final String name;
  final bool remotePlaybackOn;
  final VoidCallback onTap;

  Widget _own() => ListenableBuilder(
        listenable: cast ?? const AlwaysStoppedAnimation<double>(0),
        builder: (context, _) {
          final tv = cast?.tv;
          final (icon, now) = tv != null
              ? (Icons.tv_rounded, tv)
              : onComputer
                  ? (Icons.computer_rounded, 'A computer')
                  : (Icons.smartphone_rounded, 'This phone');
          return Align(
            alignment: Alignment.centerLeft,
            child: IconButton.filledTonal(
              key: const Key('source-chip'),
              tooltip: 'Where should the music play? Now: $now',
              onPressed: onTap,
              // The dot: others may control this phone.
              icon: Badge(isLabelVisible: remotePlaybackOn, smallSize: 8, child: Icon(icon)),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    if (!remote) return _own();
    final theme = Theme.of(context);
    final color = reconnecting ? RtColors.warning : RtColors.violet;
    final label = reconnecting ? 'Reconnecting to $name…' : 'Controlling $name';
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: 'Where should the music play?',
        child: InkWell(
          key: const Key('source-chip'),
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(reconnecting ? Icons.sync_rounded : Icons.settings_remote_rounded, size: 18, color: color),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: color)),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_drop_down_rounded, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
