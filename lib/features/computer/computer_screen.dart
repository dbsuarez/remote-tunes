import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/connection_providers.dart';
import '../cloud/cloud_config_store.dart';
import '../cloud/cloud_models.dart';
import '../../providers/providers.dart';
import 'computer_share.dart';
import '../../core/widgets/readable_width.dart';

/// Kept for as long as the app runs: leaving the screen does not switch it off.
final computerShareProvider = ChangeNotifierProvider<ComputerShare>((ref) {
  Future<CloudConfig> config() => ref.refresh(cloudConfigProvider.future);
  return ComputerShare(
    cloudReady: () async => (await config()).canRead,
    cloud: () async {
      final now = await config();
      if (!now.canRead) return null;
      final catalog = await (await ref.read(cloudServiceProvider.future)).fetchCatalog();
      return {'publicUrl': now.publicUrl, 'catalog': catalog.toJson()};
    },
  );
});

/// Whether a connected remote may switch it on (the web page, choosing to play on its computer).
final remoteComputerStartProvider = FutureProvider.autoDispose<bool>((ref) async => (await ref.watch(settingsRepositoryProvider).load()).remoteComputerStart);

/// Switches "play on a computer" on, for this phone's player.
Future<void> startComputerShare(WidgetRef ref) async {
  final core = await ref.read(playerCoreProvider.future);
  final settings = await ref.read(settingsRepositoryProvider).load();
  await ref.read(computerShareProvider).start(core.library, settings.deviceName, engine: core.engine, sleepTimer: core.sleepTimer);
}

/// "Play on a computer": the address to open there, and the digits to type.
class ComputerScreen extends ConsumerWidget {
  const ComputerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final share = ref.watch(computerShareProvider);
    final theme = Theme.of(context);
    final big = theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, color: theme.colorScheme.primary);
    return Scaffold(
      appBar: AppBar(title: const Text('Play on a computer')),
      body: ReadableWidth(child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Your songs play on the computer, from this phone. Both must be on the same Wi-Fi. Your music does not go over the '
            'internet and is not copied to the computer.',
          ),
          const SizedBox(height: 20),
          if (share.isOn) ...[
            Text('1. On the computer, open in Chrome or Edge:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final a in share.addresses) SelectableText(a, key: ValueKey('computer-address-$a'), style: big),
            const SizedBox(height: 20),
            Text('2. Type these digits there:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(share.code, key: const Key('computer-code'), style: big?.copyWith(letterSpacing: 8)),
            if (share.following)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: ListTile(
                  key: Key('computer-following'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.speaker_rounded),
                  title: Text('A computer is playing your music'),
                  subtitle: Text('The buttons here work it. This phone stays silent.'),
                ),
              ),
            const SizedBox(height: 24),
            FilledButton.tonalIcon(
              key: const Key('computer-stop'),
              onPressed: share.stop,
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Stop'),
            ),
            const SizedBox(height: 12),
            Text(
              'It keeps working with the phone locked; a notification shows while it is on. Anyone on this Wi-Fi who is good '
              'with networks could listen in, so use it on a Wi-Fi you trust.',
              style: theme.textTheme.bodySmall,
            ),
          ] else
            FilledButton.icon(
              key: const Key('computer-start'),
              onPressed: share.busy ? null : () => startComputerShare(ref),
              icon: const Icon(Icons.computer_rounded),
              label: Text(share.busy ? 'Starting…' : 'Start'),
            ),
          const SizedBox(height: 16),
          SwitchListTile(
            key: const Key('computer-remote-start'),
            contentPadding: EdgeInsets.zero,
            title: const Text('A connected remote may turn this on'),
            subtitle: const Text('So the web page can play on its computer without you touching the phone'),
            value: ref.watch(remoteComputerStartProvider).valueOrNull ?? true,
            onChanged: (v) async {
              await ref.read(settingsRepositoryProvider).setRemoteComputerStart(v);
              ref.invalidate(remoteComputerStartProvider);
            },
          ),
          if (share.problem != null) ...[
            const SizedBox(height: 16),
            Text(share.problem!, key: const Key('computer-problem'), style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      )),
    );
  }
}
