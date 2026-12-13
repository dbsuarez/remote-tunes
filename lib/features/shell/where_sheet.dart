/// "Where should the music play?" on the phone: here, a computer, a TV or another phone, with the switch
/// that lets others control this one.
library;

import 'dart:async';
import 'dart:io' show Directory, Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/widgets/place_row.dart';
import '../../providers/connection_providers.dart';
import '../../providers/providers.dart' show settingsProvider;
import '../../providers/shell_providers.dart';
import '../computer/computer_screen.dart';
import '../controller/controller_client.dart';
import '../player/player_core.dart';
import '../tv/music_cast.dart';
import '../tv/tv_copy_screen.dart';
import '../tv/tv_logs_collect.dart';
import '../tv/tv_models.dart';
import '../../data/repositories/settings_repository.dart';

/// The music on a TV: kept for as long as the app runs, whatever screen is shown.
final musicCastProvider = Provider.family<MusicCast, PlayerCore>((ref, core) {
  final cast = MusicCast(
    engine: core.engine,
    library: core.library,
    skin: () => skinToTv((ref.read(settingsProvider).valueOrNull ?? const AppSettings()).skin),
  );
  // A TV the phone knows can ask to be connected ("Connect to my phone" on the TV). Only on a real phone.
  if (Platform.isAndroid || Platform.isIOS) unawaited(cast.openDoor().catchError((Object _) {}));
  ref.onDispose(cast.dispose);
  return cast;
});

Future<void> showSourceSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // [context] and [ref] are the screen's own: they are still there after the sheet has closed.
    builder: (sheet) => _WhereSheet(screen: context, owner: ref, close: () => Navigator.of(sheet).pop()),
  );
}

class _WhereSheet extends ConsumerWidget {
  const _WhereSheet({required this.screen, required this.owner, required this.close});

  final BuildContext screen;
  final WidgetRef owner;
  final VoidCallback close;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(playerCoreProvider).valueOrNull;
    final cast = core == null ? null : ref.watch(musicCastProvider(core));
    return ListenableBuilder(
      listenable: cast ?? const AlwaysStoppedAnimation<double>(0),
      builder: (context, _) => _rows(context, ref, cast),
    );
  }

  Widget _rows(BuildContext context, WidgetRef ref, MusicCast? cast) {
    final remoteWanted = ref.watch(controlRemoteProvider);
    final client = ref.watch(controllerClientProvider);
    final conn = ref.watch(controllerStateProvider).valueOrNull ?? client.current;
    final connected = conn.status == ControllerStatus.connected || conn.status == ControllerStatus.reconnecting;
    final serving = ref.watch(remotePlaybackProvider);
    final computer = ref.watch(computerShareProvider);
    final remote = remoteWanted && connected;
    final tv = remote ? null : cast?.tv;
    final onComputer = !remote && tv == null && computer.following;

    // This phone's own music is what goes somewhere else, so it is shown first.
    void ownMusic() => owner.read(controlRemoteProvider.notifier).state = false;
    Future<void> leaveTv() async {
      if (cast?.tv != null) await cast!.toggle(screen);
    }

    void shareScreen() {
      owner.read(remotePlaybackProvider.notifier).state = true;
      close();
      GoRouter.of(screen).push(AppRoutes.remotePlayback);
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Where should the music play?', style: Theme.of(context).textTheme.titleMedium),
              ),
              PlaceRow(
                key: const Key('place-phone'),
                icon: Icons.smartphone_rounded,
                title: 'This phone',
                says: 'Play the music that is on this phone',
                chosen: !remote && tv == null && !computer.following,
                onTap: () {
                  final share = owner.read(computerShareProvider);
                  ownMusic();
                  close();
                  unawaited(leaveTv().then((_) => share.takeBack()));
                },
              ),
              PlaceRow(
                key: const Key('place-computer'),
                icon: Icons.computer_rounded,
                title: 'A computer',
                says: onComputer
                    ? 'A computer is playing your music'
                    : computer.isOn
                        ? 'On: tap for the address and digits'
                        : 'Shows the address and digits to type there',
                chosen: onComputer,
                onTap: () {
                  ownMusic();
                  close();
                  unawaited(leaveTv());
                  if (!computer.isOn) unawaited(startComputerShare(owner));
                  Navigator.of(screen).push(MaterialPageRoute<void>(builder: (_) => const ComputerScreen()));
                },
              ),
              PlaceRow(
                key: const Key('place-tv'),
                icon: Icons.tv_rounded,
                title: 'A TV',
                says: tv != null ? 'Playing on $tv' : 'Finds TVs on your Wi-Fi',
                chosen: tv != null,
                onTap: cast == null
                    ? null
                    : () {
                        final share = owner.read(computerShareProvider);
                        ownMusic();
                        close();
                        if (cast.tv == null) unawaited(share.takeBack().then((_) => screen.mounted ? cast.toggle(screen) : null));
                      },
              ),
              if (tv != null && cast?.link != null)
                PlaceRow(
                  key: const Key('place-tv-copy'),
                  icon: Icons.drive_file_move_rounded,
                  title: 'Copy songs to this TV',
                  says: 'So $tv can hold a party with no phone',
                  onTap: () {
                    final link = cast!.link!;
                    close();
                    Navigator.of(screen).push(MaterialPageRoute<void>(builder: (_) => TvCopyScreen(link: link)));
                  },
                ),
              if (tv != null && cast?.link != null && Directory(tvLogsFolder(tv)).existsSync())
                PlaceRow(
                  key: const Key('place-tv-logs'),
                  icon: Icons.bug_report_outlined,
                  title: 'Logs from this TV',
                  says: 'Saved on $tv when something went wrong there',
                  onTap: () {
                    close();
                    Navigator.of(screen).push(MaterialPageRoute<void>(builder: (_) => TvLogsScreen(folder: tvLogsFolder(tv), tv: tv)));
                  },
                ),
              PlaceRow(
                key: const Key('place-other'),
                icon: Icons.settings_remote_rounded,
                title: connected ? 'Controlling ${conn.playerName ?? 'a Player'}' : 'Another phone',
                says: connected ? 'This phone is its remote' : 'Find it, and this phone becomes its remote',
                chosen: remote,
                trailing: connected
                    ? TextButton(
                        onPressed: () {
                          ownMusic();
                          client.disconnect();
                          close();
                        },
                        child: const Text('Disconnect'),
                      )
                    : null,
                onTap: () {
                  owner.read(controlRemoteProvider.notifier).state = true;
                  close();
                  if (!connected) GoRouter.of(screen).push(AppRoutes.connect);
                },
              ),
              const Divider(height: 8),
              PlaceRow(
                key: const Key('place-share'),
                icon: serving ? Icons.cast_connected_rounded : Icons.cast_rounded,
                title: 'Let others control this phone',
                says: serving ? 'On. Tap for the pairing code.' : 'Another phone or the web page as its remote',
                trailing: Switch(
                  key: const Key('place-share-switch'),
                  value: serving,
                  onChanged: (v) => v ? shareScreen() : owner.read(remotePlaybackProvider.notifier).state = false,
                ),
                onTap: shareScreen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
