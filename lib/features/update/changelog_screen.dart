import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../../core/widgets/empty_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'changelog.dart';
import 'update_controller.dart';
import 'update_service.dart';
import '../../core/widgets/readable_width.dart';

/// What changed in each version. The list is kept in the app (`assets/changelog.md`), so it is read here with no trip to
/// GitHub; a version newer than the installed one that GitHub already has is added on top when the internet answers.
class ChangelogScreen extends ConsumerStatefulWidget {
  const ChangelogScreen({super.key});

  @override
  ConsumerState<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends ConsumerState<ChangelogScreen> {
  late Future<List<ReleaseNote>> _releases = _load();

  Future<List<ReleaseNote>> _load() async {
    final bundled = parseChangelog(await rootBundle.loadString('assets/changelog.md'));
    final known = {for (final r in bundled) r.version};
    // Versions that are out but not in this app yet (the newest first), best effort: nothing is said if it cannot be asked.
    var newer = <ReleaseNote>[];
    try {
      final online = await ref.read(updateCheckerProvider).recentReleases(limit: 6);
      newer = [
        for (final r in online)
          if (!known.contains(r.version))
            if (cleanReleaseNotes(r.notes) case final text when text.isNotEmpty) ReleaseNote(version: r.version, title: r.title, notes: text, published: r.published),
      ];
    } catch (_) {}
    return [...newer, ...bundled];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final installed = ref.watch(updateProvider).installed;
    return Scaffold(
      appBar: AppBar(title: const Text("What's new")),
      body: ReadableWidth(child: SafeArea(
        child: FutureBuilder<List<ReleaseNote>>(
          future: _releases,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        snap.error is UpdateException
                            ? (snap.error as UpdateException).message
                            : "Couldn't load the release notes.",
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () => setState(() => _releases = _load()),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return const Center(child: EmptyStateAnimation(message: 'No releases yet.'));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 32),
              itemBuilder: (context, i) {
                final r = items[i];
                final date = r.published == null
                    ? ''
                    : ' · ${r.published!.year}-${r.published!.month.toString().padLeft(2, '0')}-${r.published!.day.toString().padLeft(2, '0')}';
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Version ${r.version}', style: theme.textTheme.titleMedium),
                        if (r.version == installed) ...[
                          const SizedBox(width: 8),
                          Chip(
                            label: const Text('installed'),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      '${r.title.isEmpty ? '' : r.title}$date',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    r.notes.isEmpty ? const Text('No notes for this version.') : ReleaseNotesText(r.notes),
                  ],
                );
              },
            );
          },
        ),
      )),
    );
  }
}

/// The notes of one version: lines that start with `- ` are bullets, `**words**` are bold (here and in the dialog before an
/// update).
class ReleaseNotesText extends StatelessWidget {
  const ReleaseNotesText(this.text, {super.key});

  final String text;

  static TextSpan _bold(String line, TextStyle? base) {
    final parts = line.split('**');
    return TextSpan(
      style: base,
      children: [for (var i = 0; i < parts.length; i++) TextSpan(text: parts[i], style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final raw in text.split(RegExp(r'\r?\n')))
          if (raw.trim().isNotEmpty)
            if (raw.trimLeft().startsWith('- ') || raw.trimLeft().startsWith('* '))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: base),
                    Expanded(child: Text.rich(_bold(raw.trimLeft().substring(2), base))),
                  ],
                ),
              )
            else
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text.rich(_bold(raw.trim(), base))),
      ],
    );
  }
}
