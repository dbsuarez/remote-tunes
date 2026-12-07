/// Crossfade for when this page plays on its own (in-sync follows the phone's own setting).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'web_app.dart' show webStorageProvider;
import 'web_skin.dart';

const crossfadeChoices = [0, 2, 3, 5, 8, 12];

String _said(int seconds) => seconds == 0 ? 'Off' : '$seconds seconds';

final webCrossfadeProvider = StateProvider<int>((ref) {
  try {
    return ref.watch(webStorageProvider).crossfadeSeconds;
  } catch (_) {
    // Nothing to remember it in (a test): off.
    return 0;
  }
});

/// The line of the ⋮ that sets it.
WebMenuItem crossfadeMenuItem(BuildContext context, WidgetRef ref) => WebMenuItem(
      key: const Key('web-crossfade'),
      icon: Icons.compare_arrows_rounded,
      label: 'Crossfade: ${_said(ref.read(webCrossfadeProvider))}',
      run: () async {
        final now = ref.read(webCrossfadeProvider);
        final chosen = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Crossfade between songs'),
            children: [
              for (final s in crossfadeChoices)
                SimpleDialogOption(
                  key: ValueKey('web-crossfade-$s'),
                  onPressed: () => Navigator.pop(context, s),
                  child: Row(children: [Expanded(child: Text(_said(s))), if (s == now) const Icon(Icons.check_rounded, size: 18)]),
                ),
            ],
          ),
        );
        if (chosen == null) return;
        ref.read(webCrossfadeProvider.notifier).state = chosen;
        try {
          await ref.read(webStorageProvider).setCrossfadeSeconds(chosen);
        } catch (_) {}
      },
    );
