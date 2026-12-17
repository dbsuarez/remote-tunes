import 'features/cloud/cloud_pickers.dart';
import 'features/cloud/cloud_pickers_phone.dart';
import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/repositories/drift_recent_links_store.dart';
import 'features/group/group_follower_service.dart';
import 'features/group/group_providers.dart';
import 'features/karaoke/lyric_stage.dart' show StageParts, backdropFilePickerProvider, stagePartsProvider;
import 'features/library/folder_browser.dart' show showFileBrowser;
import 'features/tv/tv_app.dart';
import 'features/tv/tv_device.dart';
import 'features/tv/tv_link.dart';
import 'features/tv/tv_log.dart';
import 'features/tv/tv_log_file.dart';
import 'providers/connection_providers.dart';
import 'providers/library_providers.dart';
import 'providers/providers.dart' show settingsProvider;
import 'providers/recent_links.dart';
import 'core/app_orientation.dart';
import 'features/karaoke/party_admin.dart';
import 'features/shell/launcher_shortcuts.dart';
import 'features/to_try/to_try.dart';

/// Nothing network-related (Supabase, discovery, audio) starts here: Local mode
/// must work with no internet (docs/00_PROJECT_OVERVIEW.md). Those start only
/// when the user opens Player or Controller mode.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // What goes wrong is remembered for Send log (and goes where it always went).
  final shown = FlutterError.onError;
  FlutterError.onError = (details) {
    TvLog.instance.add('error: ${details.exceptionAsString()}');
    shown?.call(details);
  };
  final uncaught = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    TvLog.instance.add('error: $error');
    return uncaught?.call(error, stack) ?? false;
  };
  TvLink.onLog = keepTvLog;
  // A television shows the karaoke words that a phone sends it, and nothing else.
  final device = await tvDeviceInfo();
  // The owner's "To try" list: whether it is shown, and the marks made here.
  await loadToTry();
  if (device.tv) {
    runApp(ProviderScope(child: TvApp(name: device.name)));
    return;
  }
  // Opened by the Party icon, or kept to karaoke by the admin: the first screen is the party's cover, not the player.
  await Future.wait([readStartedFor(), PartyAdmin.load()]);
  // Phones and tablets turn with the phone (the setting can keep them upright: read again once the settings are in).
  AppOrientation.start(followPhone: true);
  runApp(
    ProviderScope(
      overrides: [
        // The Cloud Library settings can be filled from a notes file picked on the phone.
        cloudNotesPickerProvider.overrideWithValue(pickNotesFile),
        cloudCoverPickerProvider.overrideWithValue(pickCoverFile),
        // The lyrics background (a picture or a video) is chosen from the phone's files.
        // What the full-screen lyrics show comes from the settings.
        stagePartsProvider.overrideWith((ref) {
          final s = ref.watch(settingsProvider).valueOrNull;
          return (
            upright: StageParts.decode(s?.stagePartsUpright, StageParts.standardUpright),
            sideways: StageParts.decode(s?.stagePartsSideways, StageParts.standard),
          );
        }),
        backdropFilePickerProvider.overrideWithValue(
          (context, extensions, title) => showFileBrowser(
            context,
            title: title,
            extensions: extensions,
            needsAllFiles: true,
            systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
          ),
        ),
        // Recent links live in the phone's database.
        recentLinksStoreProvider.overrideWith(
          (ref) => DriftRecentLinksStore(ref.watch(recentUrlsRepositoryProvider)),
        ),
        // Group play (this phone plays along with the Player) needs audio, so
        // only the phone app has it.
        groupFollowerProvider.overrideWith((ref) {
          final f = GroupFollowerService(client: ref.watch(controllerClientProvider));
          ref.onDispose(() => unawaited(f.dispose()));
          return f;
        }),
      ],
      child: const RemoteTunesApp(),
    ),
  );
}
