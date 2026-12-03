/// The backup files kept in a folder: seeing, restoring, renaming and deleting them without leaving
/// the app. Phone only.
library;

import '../../core/widgets/empty_state.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../providers/providers.dart' show settingsRepositoryProvider;
import '../library/folder_browser.dart';

/// The folder backups were last saved to, kept between runs.
const backupFolderKey = 'backup_folder';

const backupFileTypes = {'.rtbackup', '.rtambience'};

typedef BackupFile = ({String path, String name, DateTime changed, int bytes});

/// The backups in [folder] (not in folders inside it), the newest first.
List<BackupFile> backupFilesIn(String folder) {
  final out = <BackupFile>[];
  for (final entry in Directory(folder).listSync(followLinks: false)) {
    if (entry is! File || !backupFileTypes.contains(p.extension(entry.path).toLowerCase())) continue;
    final info = entry.statSync();
    out.add((path: entry.path, name: p.basename(entry.path), changed: info.modified, bytes: info.size));
  }
  out.sort((a, b) {
    final newer = b.changed.compareTo(a.changed);
    return newer != 0 ? newer : b.name.compareTo(a.name);
  });
  return out;
}

/// Renames a backup, keeping its type. Never replaces another file: throws with a plain reason.
String renameBackup(String path, String name) {
  final clean = name.trim();
  if (clean.isEmpty || clean.contains('/') || clean.contains('\\') || clean.startsWith('.')) {
    throw const FormatException('Give it a name without slashes.');
  }
  final ext = p.extension(path);
  final to = p.join(p.dirname(path), clean.toLowerCase().endsWith(ext.toLowerCase()) ? clean : '$clean$ext');
  if (to == path) return path;
  if (File(to).existsSync()) throw const FormatException('A file of that name is there already.');
  File(path).renameSync(to);
  return to;
}

/// "Saved backups": pops with the path of the one to restore.
class BackupFilesScreen extends ConsumerStatefulWidget {
  const BackupFilesScreen({super.key});

  @override
  ConsumerState<BackupFilesScreen> createState() => _BackupFilesScreenState();
}

class _BackupFilesScreenState extends ConsumerState<BackupFilesScreen> with WidgetsBindingObserver {
  String? _folder;
  List<BackupFile>? _files;

  /// Why the list cannot be shown.
  String? _problem;

  /// Android hides files like these without All files access.
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's settings.
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final folder = _folder ?? await ref.read(settingsRepositoryProvider).readValue(backupFolderKey);
    final all = await ref.read(fileAccessProvider).canWriteAll();
    if (!mounted) return;
    List<BackupFile>? files;
    String? problem;
    if (folder != null && folder.isNotEmpty) {
      try {
        files = backupFilesIn(folder);
      } catch (_) {
        problem = "That folder couldn't be read.";
      }
    }
    setState(() {
      _folder = folder;
      _files = files;
      _problem = problem;
      _hidden = !all;
    });
  }

  Future<void> _choose() async {
    final folder = await showFolderBrowser(context, title: 'Where your backups are', action: 'Show this folder');
    if (folder == null || !mounted) return;
    await ref.read(settingsRepositoryProvider).writeValue(backupFolderKey, folder);
    _folder = folder;
    await _load();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _rename(BackupFile file) async {
    final field = TextEditingController(text: p.basenameWithoutExtension(file.name));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename the backup'),
        content: TextField(key: const Key('backup-name'), controller: field, autofocus: true, maxLength: 80),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              key: const Key('backup-name-save'), onPressed: () => Navigator.pop(ctx, field.text), child: const Text('Rename')),
        ],
      ),
    );
    if (name == null || !mounted) return;
    try {
      renameBackup(file.path, name);
    } on FormatException catch (e) {
      _say(e.message);
    } catch (_) {
      _say("Android didn't allow renaming it.");
    }
    await _load();
  }

  Future<void> _delete(BackupFile file) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this backup?'),
        content: Text('${file.name}\n\nThe file is removed from the phone. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('backup-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      File(file.path).deleteSync();
    } catch (_) {
      _say("Android didn't allow deleting it.");
    }
    await _load();
  }

  static String _size(int bytes) =>
      bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folder = _folder;
    final files = _files;
    String two(int n) => n.toString().padLeft(2, '0');
    String when(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved backups'),
        actions: [
          IconButton(
              key: const Key('backup-folder'),
              tooltip: 'Another folder',
              icon: const Icon(Icons.folder_open_rounded),
              onPressed: _choose),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hidden)
            MaterialBanner(
              content: const Text('Android shows backup files only with All files access.'),
              actions: [TextButton(onPressed: () => ref.read(fileAccessProvider).openSettings(), child: const Text('Allow'))],
            ),
          if (folder != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(folder, style: theme.textTheme.bodySmall),
            ),
          Expanded(
            child: folder == null
                ? Center(
                    child: FilledButton.icon(
                      key: const Key('backup-choose-folder'),
                      onPressed: _choose,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Choose the folder'),
                    ),
                  )
                : (files == null || files.isEmpty)
                    ? Center(
                        child: _problem == null
                            ? const EmptyStateAnimation(message: 'No backups in this folder.')
                            : Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(_problem!, textAlign: TextAlign.center),
                              ),
                      )
                    : ListView.builder(
                        itemCount: files.length,
                        itemBuilder: (context, i) {
                          final file = files[i];
                          final ambience = file.name.toLowerCase().endsWith('.rtambience');
                          return ListTile(
                            key: ValueKey('backup-file-${file.name}'),
                            leading: Icon(ambience ? Icons.spa_rounded : Icons.library_music_rounded),
                            title: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${ambience ? 'Ambience' : 'Library'} · ${when(file.changed)} · ${_size(file.bytes)}'),
                            onTap: () => Navigator.pop(context, file.path),
                            trailing: PopupMenuButton<String>(
                              key: ValueKey('backup-menu-${file.name}'),
                              onSelected: (choice) => switch (choice) {
                                'restore' => Navigator.pop(context, file.path),
                                'rename' => _rename(file),
                                _ => _delete(file),
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'restore', child: Text('Restore')),
                                PopupMenuItem(value: 'rename', child: Text('Rename')),
                                PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
