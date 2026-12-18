/// Before an update: what changed in every version since the installed one (newest first), with the Download button in the
/// same dialog, on the phone and on the TV (the remote starts on Download; Up and Down scroll the list).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'changelog_screen.dart' show ReleaseNotesText;
import 'update_controller.dart';
import 'update_service.dart' show ReleaseNote;

/// The Update button (Settings, the Home banner, the TV): looks on GitHub for the newest version, shows what is new, and installs
/// it when Download is tapped. Already read for this version (Update tapped again after a cancelled install): straight to the
/// install.
Future<void> startUpdate(BuildContext context, WidgetRef ref, {bool tv = false}) async {
  final updates = ref.read(updateProvider.notifier);
  final u = ref.read(updateProvider);
  if (u.info == null) return;
  if (updates.notesSeen == u.info!.version) {
    await updates.install();
    return;
  }
  final notes = await updates.whatsNew();
  if (notes == null || !context.mounted) return;
  final info = ref.read(updateProvider).info!;
  final go = await showDialog<bool>(
    context: context,
    builder: (_) => UpdateNotesDialog(version: info.version, installed: ref.read(updateProvider).installed, notes: notes, tv: tv),
  );
  if (go != true) return;
  updates.notesSeen = info.version;
  await updates.install(lookAgain: false);
}

class UpdateNotesDialog extends StatefulWidget {
  const UpdateNotesDialog({super.key, required this.version, required this.installed, required this.notes, this.tv = false});

  final String version;
  final String? installed;

  /// Newest first.
  final List<ReleaseNote> notes;
  final bool tv;

  @override
  State<UpdateNotesDialog> createState() => _UpdateNotesDialogState();
}

class _UpdateNotesDialogState extends State<UpdateNotesDialog> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Up and Down scroll the notes (the remote has no touch); Left and Right go between the buttons.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || !_scroll.hasClients) return KeyEventResult.ignored;
    final step = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowDown => 160.0,
      LogicalKeyboardKey.arrowUp => -160.0,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    final p = _scroll.position;
    unawaited(_scroll.animateTo((p.pixels + step).clamp(0, p.maxScrollExtent), duration: const Duration(milliseconds: 150), curve: Curves.easeOut));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    // A strong ring on the button the remote is on, to see from the sofa.
    final ring = widget.tv
        ? ButtonStyle(
            side: WidgetStateProperty.resolveWith(
                (s) => BorderSide(width: 3, color: s.contains(WidgetState.focused) ? Colors.white : Colors.transparent)))
        : null;
    return Focus(
      onKeyEvent: _key,
      child: AlertDialog(
        key: const Key('update-notes'),
        title: Text('Update to ${widget.version}'),
        content: SizedBox(
          width: widget.tv ? 900 : 560,
          height: size.height * (widget.tv ? 0.6 : 0.55),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.installed == null ? "What's new:" : "You have ${widget.installed}. What's new:",
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              // Android closes the app to put the new one in, and on a TV its install screen goes with it.
              Text(
                'While it installs the app closes; it opens again by itself, or open it again in a moment.',
                key: const Key('update-closes-note'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: ListView.separated(
                    key: const Key('update-notes-list'),
                    controller: _scroll,
                    padding: const EdgeInsets.only(right: 12),
                    itemCount: widget.notes.length,
                    separatorBuilder: (_, __) => const Divider(height: 28),
                    itemBuilder: (context, i) {
                      final r = widget.notes[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Version ${r.version}', style: theme.textTheme.titleMedium),
                          if (r.title.isNotEmpty)
                            Text(r.title, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          const SizedBox(height: 8),
                          r.notes.isEmpty ? const Text('No notes for this version.') : ReleaseNotesText(r.notes),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(key: const Key('update-not-now'), style: ring, onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
          FilledButton.icon(
            key: const Key('update-download'),
            style: ring,
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.download_rounded),
            label: const Text('Download and install'),
          ),
        ],
      ),
    );
  }
}
