import 'package:flutter/material.dart' hide KeepAlive;
import 'features/music/sleep_timer_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/accent.dart';
import 'core/constants.dart';
import 'core/haptics.dart';
import 'core/keep_alive.dart';
import 'core/router/app_router.dart';
import 'core/search_history.dart';
import 'features/tv/tv_link.dart';
import 'features/tv/tv_log.dart';
import 'features/update/update_controller.dart';
import 'providers/connection_providers.dart';
import 'core/song_list_style.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/skin.dart';
import 'providers/providers.dart';

class RemoteTunesApp extends ConsumerStatefulWidget {
  const RemoteTunesApp({super.key, this.initialLocation = AppRoutes.home});

  /// The page to open first (tests open a page directly).
  final String initialLocation;

  @override
  ConsumerState<RemoteTunesApp> createState() => _RemoteTunesAppState();
}

class _RemoteTunesAppState extends ConsumerState<RemoteTunesApp> with WidgetsBindingObserver {
  late final GoRouter _router = createRouter(initialLocation: widget.initialLocation);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    KeepAlive.onProblem = logProblem;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (TvLink.open.isNotEmpty) TvLog.instance.add('the app on this phone: ${state.name}');
    // Back from Android's install screen or its "allow installs" switch.
    if (state == AppLifecycleState.resumed) {
      ref.read(updateProvider.notifier).onResumed().catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    // Song list text size follows the saved setting.
    ref.listen(settingsProvider, (_, next) {
      final settings = next.valueOrNull;
      if (settings == null) return;
      ref.read(songListSizeProvider.notifier).state = settings.songListSize;
      ref.read(queueOpensAtPlayingProvider.notifier).state = settings.queueScrollToCurrent;
      Haptics.enabled = settings.hapticsEnabled;
      SleepTimerMemory.most = settings.sleepMost;
      ref.read(accentFromArtProvider.notifier).state = settings.accentFromArt;
      // The saved searches are picked up once; after that the list is saved
      // whenever it changes (below).
      ref.read(searchHistoryProvider.notifier).load(settings.searchHistory);
      // Loudness evening follows the setting (once this phone's player exists).
      ref
          .read(playerCoreProvider)
          .valueOrNull
          ?.localEngine
          .setReplayGainMode(settings.replayGainMode)
          .catchError((Object _) {});
      ref
          .read(playerCoreProvider)
          .valueOrNull
          ?.localEngine
          .setCrossfade(settings.crossfadeSeconds)
          .catchError((Object _) {});
      ref
          .read(playerCoreProvider)
          .valueOrNull
          ?.localEngine
          .setSkipSilence(settings.skipSilence)
          .catchError((Object _) {});
    });
    ref.listen(searchHistoryProvider, (prev, next) {
      if (prev == null || identical(prev, next)) return;
      // What was just read from storage is not written back.
      if (identical(next, ref.read(searchHistoryProvider.notifier).fromStorage)) return;
      ref.read(settingsRepositoryProvider).setSearchHistory(next).catchError((Object _) {});
    });
    final skinTheme =
        AppTheme.dark(skin: ref.watch(settingsProvider).valueOrNull?.skin ?? Skin.remoteTunes);
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: skinTheme,
      darkTheme: skinTheme,
      themeMode: ThemeMode.dark,
      routerConfig: _router,
      // A phone on its side is low: every top bar is a little shorter, to leave the page more room.
      builder: (context, child) {
        if (MediaQuery.sizeOf(context).height >= 500) return child!;
        final theme = Theme.of(context);
        return Theme(data: theme.copyWith(appBarTheme: theme.appBarTheme.copyWith(toolbarHeight: 48)), child: child!);
      },
    );
  }
}
