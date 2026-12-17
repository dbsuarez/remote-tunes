/// On the TV's waiting page: look for a newer version, download it and open Android's installer, all with the TV's remote,
/// so the TV is sideloaded only the first time. The same updater as the phone's (it picks the file for this TV's chip).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../update/update_controller.dart';
import '../update/update_notes_dialog.dart';

class TvUpdateButton extends ConsumerStatefulWidget {
  const TvUpdateButton({super.key, this.takeFocus = true});

  /// The remote starts on it (false: another button of the page comes first, Start a party).
  final bool takeFocus;

  @override
  ConsumerState<TvUpdateButton> createState() => _TvUpdateButtonState();
}

class _TvUpdateButtonState extends ConsumerState<TvUpdateButton> with WidgetsBindingObserver {
  final _focus = FocusNode(debugLabel: 'tv update');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // An update installed since last time: its downloaded file goes (RemoteTunes/updates).
    unawaited(ref.read(updateProvider.notifier).tidy());
    // The remote is on it from the start, unless the page has a button that comes first.
    if (widget.takeFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's "allow installs" switch or its install screen.
    if (state == AppLifecycleState.resumed) unawaited(ref.read(updateProvider.notifier).onResumed().catchError((Object _) {}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    super.dispose();
  }

  void _press(UpdateState u) {
    final updates = ref.read(updateProvider.notifier);
    final job = u.status == UpdateStatus.available || u.status == UpdateStatus.needsPermission ? startUpdate(context, ref, tv: true) : updates.check();
    unawaited(job.catchError((Object _) {}));
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(updateProvider);
    final app = ref.watch(installedAppProvider).valueOrNull;
    final busy = u.status == UpdateStatus.checking || u.status == UpdateStatus.downloading || u.status == UpdateStatus.installing;
    final label = switch (u.status) {
      UpdateStatus.available || UpdateStatus.needsPermission => 'Install ${u.info?.version ?? 'the update'}',
      UpdateStatus.checking => 'Looking...',
      UpdateStatus.downloading => 'Downloading ${(u.progress * 100).round()}%',
      UpdateStatus.installing => 'Installing...',
      _ => 'Check for update',
    };
    final note = switch (u.status) {
      UpdateStatus.upToDate => 'You have the newest version.',
      UpdateStatus.available => u.message ?? 'Version ${u.info?.version} is ready.',
      UpdateStatus.installing || UpdateStatus.needsPermission || UpdateStatus.failed => u.message ?? 'Something went wrong.',
      _ => app?.long ?? '',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          key: const Key('tv-update'),
          focusNode: _focus,
          style: ButtonStyle(
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 28, vertical: 18)),
            // A strong ring, to see from the sofa that the remote is on it.
            side: WidgetStateProperty.resolveWith(
                (s) => BorderSide(width: 4, color: s.contains(WidgetState.focused) ? Colors.white : Colors.transparent)),
          ),
          // Not switched off while busy: a button that is off loses the remote's focus.
          onPressed: busy ? () {} : () => _press(u),
          icon: const Icon(Icons.system_update_rounded),
          label: Text(label),
        ),
        const SizedBox(height: 8),
        // (A failed install says why and where the file is: a few lines.)
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
      ],
    );
  }
}
