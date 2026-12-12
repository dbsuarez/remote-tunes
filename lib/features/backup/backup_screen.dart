import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers/library_providers.dart';
import '../ambience/ambience_backup.dart';
import '../ambience/ambience_controller.dart' show AmbienceException;
import '../library/folder_browser.dart';
import '../library/import_actions.dart';
import '../../providers/providers.dart';
import '../cloud/cloud_config_store.dart';
import '../cloud/cloud_models.dart';
import 'backup_files.dart';
import 'cloud_lock.dart';
import 'backup_models.dart';
import 'backup_service.dart';
import 'match_by_hand.dart';
import '../../core/format.dart';
import '../../core/widgets/readable_width.dart';

/// Where backup files are saved to and read from (replaced in tests).
abstract class BackupPicker {
  /// Saves [bytes] as [fileName] where the user chooses; false if they cancelled.
  Future<bool> save(BuildContext context, String fileName, Uint8List bytes);

  /// Lets the user choose a backup file; null if they cancelled.
  Future<Uint8List?> pickFile(BuildContext context);

  /// Lets the user choose a folder; null if they cancelled.
  Future<String?> pickFolder(BuildContext context);
}

/// The app's own browser, with Android's screens in its menu and for where Android refuses.
class BrowserBackupPicker implements BackupPicker {
  BrowserBackupPicker({this.onSaved});

  /// Told the folder a backup was saved in.
  final Future<void> Function(String folder)? onSaved;

  static const _types = {'rtbackup', 'zip', 'json'};

  @override
  Future<bool> save(BuildContext context, String fileName, Uint8List bytes) async {
    final folder = await showFolderBrowser(
      context,
      title: 'Save the backup',
      action: 'Save here',
      showTypes: _types,
      systemPicker: () => FilePicker.platform.getDirectoryPath(),
    );
    if (folder == null) return false;
    try {
      await writeNewFile(folder, fileName, bytes);
      await onSaved?.call(folder);
      return true;
    } on FileSystemException {
      if (!context.mounted) return false;
      final other = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Android didn't allow saving there"),
          content: const Text('Choose the Download or Documents folder, turn on All files access in Settings, '
              "or save with Android's own screen."),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Android's screen")),
          ],
        ),
      );
      if (other != true) return false;
      return await FilePicker.platform.saveFile(dialogTitle: 'Save the backup', fileName: fileName, bytes: bytes) != null;
    }
  }

  @override
  Future<Uint8List?> pickFile(BuildContext context) async {
    final path = await showFileBrowser(
      context,
      title: 'Choose a backup',
      extensions: _types,
      needsAllFiles: true,
      systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
    );
    return path == null ? null : File(path).readAsBytes();
  }

  @override
  Future<String?> pickFolder(BuildContext context) => showFolderBrowser(
        context,
        title: 'Choose a folder',
        action: 'Use this folder',
        systemPicker: () => FilePicker.platform.getDirectoryPath(),
      );
}

/// Writes [bytes] into [folder] without replacing anything: a taken name gets a number.
Future<File> writeNewFile(String folder, String fileName, Uint8List bytes) async {
  final dot = fileName.lastIndexOf('.');
  final base = dot > 0 ? fileName.substring(0, dot) : fileName;
  final ext = dot > 0 ? fileName.substring(dot) : '';
  var file = File('$folder/$fileName');
  for (var n = 2; await file.exists(); n++) {
    file = File('$folder/$base ($n)$ext');
  }
  try {
    return await file.writeAsBytes(bytes, flush: true);
  } catch (_) {
    // Half a backup is worse than none (the phone is full, the card was taken out).
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
    rethrow;
  }
}

final backupPickerProvider = Provider<BackupPicker>((ref) => BrowserBackupPicker(
    onSaved: (folder) => ref.read(settingsRepositoryProvider).writeValue(backupFolderKey, folder)));

final backupServiceProvider = FutureProvider<BackupService>((ref) async {
  final import = await ref.watch(importServiceProvider.future);
  return BackupService(
    db: ref.watch(databaseProvider),
    settings: ref.watch(settingsRepositoryProvider),
    exclusions: import.exclusions,
    copiedSongsDir: import.libraryDirPath,
    folders: import.foldersStore,
    prefs: SharedPreferences.getInstance,
    artDir: import.artDirPath,
  );
});

/// How many covers there are and how big (for the switch's subtitle).
final backupArtSummaryProvider = FutureProvider.autoDispose<({int count, int bytes})>((ref) async {
  return (await ref.watch(backupServiceProvider.future)).artSummary();
});

/// Settings > Backup and restore: a file with the playlists, hearts, counts, lyrics and
/// settings (not the music), and putting one back, possibly on another phone.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _lyrics = true;
  bool _settings = true;
  bool _art = true;
  bool _activity = true;
  bool _history = true;
  bool _restoreHistory = true;
  bool _restoreArt = true;
  bool _busy = false;
  bool _cloud = false;
  int _copies = 0;

  BackupData? _loaded;
  String? _root;
  bool _restoreLyrics = true;
  bool _restoreSettings = true;
  int _songsInLibrary = -1;

  @override
  void initState() {
    super.initState();
    _countCopies();
  }

  Future<void> _countCopies() async {
    try {
      final n = (await (await ref.read(backupServiceProvider.future)).copiedSongs()).length;
      if (mounted) setState(() => _copies = n);
    } catch (_) {}
  }

  /// Puts the songs added with "Add songs" in a folder the user picks, so they exist outside the app.
  Future<void> _exportCopies() async {
    final dir = await ref.read(backupPickerProvider).pickFolder(context);
    if (dir == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await (await ref.read(backupServiceProvider.future)).exportCopies(dir);
      _say(r.failed == 0
          ? 'Copied ${r.copied} song${r.copied == 1 ? '' : 's'} to the folder.'
          : 'Copied ${r.copied}; ${r.failed} could not be copied.');
    } catch (_) {
      _say("The songs couldn't be copied. Try another folder.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Ambience goes in a file of its own: its sounds are large.
  Future<void> _backUpAmbience() async {
    final folder = await ref.read(backupPickerProvider).pickFolder(context);
    if (folder == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ambience = await ref.read(ambienceForBackupProvider)();
      if (ambience == null) return _say("Ambience isn't available on this phone.");
      final missing = <String>[];
      final file = await writeAmbienceBackup(ambience, folder, missing: missing);
      await ref.read(settingsRepositoryProvider).writeValue(backupFolderKey, folder);
      final size = await file.length();
      _say(describeBackup(file.uri.pathSegments.last, formatBytes(size, mbDecimals: 1), missing));
    } catch (_) {
      _say("Ambience couldn't be saved there. Try the Download folder.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The backups in their folder: see, rename, delete, or pick one to restore.
  Future<void> _savedBackups() async {
    final path = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const BackupFilesScreen()));
    if (path == null || !mounted) return;
    if (path.toLowerCase().endsWith('.rtambience')) return _restoreAmbience(path);
    await _chooseFile(path);
  }

  Future<void> _restoreAmbience([String? chosen]) async {
    final path = chosen ?? await ref.read(ambienceBackupPickerProvider)(context);
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ambience = await ref.read(ambienceForBackupProvider)();
      if (ambience == null) return _say("Ambience isn't available on this phone.");
      _say(describeRestore(await restoreAmbienceBackup(ambience, path)));
    } on AmbienceException catch (e) {
      _say(e.message);
    } catch (_) {
      _say("The Ambience backup couldn't be put back.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _makeBackup() async {
    setState(() => _busy = true);
    try {
      final service = await ref.read(backupServiceProvider.future);
      final data = await service.create(
          lyrics: _lyrics, settings: _settings, art: _art, activity: _activity, history: _history);
      if (_cloud) {
        final config = await ref.read(cloudConfigStoreProvider).load();
        if (!mounted) return;
        final password = await _askNewPassword();
        // Without a password nothing is saved, rather than a backup that quietly lacks them.
        if (password == null) return _say('Nothing was saved.');
        data.cloudLocked = await ref.read(cloudLockProvider).lock(config, password);
        if (!mounted) return;
      }
      final bytes = data.encode();
      if (bytes.length > BackupData.mostBytes) return _say('That backup is too big. Turn off "Include album art" and try again.');
      final d = data.created;
      final name = 'RemoteTunes-${formatDay(d)}.rtbackup';
      if (!mounted) return;
      final saved = await ref.read(backupPickerProvider).save(context, name, bytes);
      if (!mounted) return;
      if (!saved) {
        _say('Nothing was saved.');
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Backup saved'),
            content: Text(
              '$name\n\n${_describe(data)}\n\nSize: ${formatBytes(bytes.length, mbDecimals: 1)}. '
              'Copy it to the other phone, then use "Restore from a backup" there.',
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
    } catch (_) {
      _say("The backup couldn't be saved. Try another folder.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askNewPassword() => showDialog<String>(context: context, builder: (_) => const _NewPasswordDialog());

  /// Offers to put back the Cloud Library settings a backup holds, behind their password.
  Future<void> _restoreCloud(Map<String, dynamic> locked) async {
    final now = await ref.read(cloudConfigStoreProvider).load();
    if (!mounted) return;
    final config = await showDialog<CloudConfig>(
      context: context,
      builder: (_) => _UnlockDialog(
        replaces: now.publicUrl.isNotEmpty || now.accessKeyId.isNotEmpty,
        unlock: (password) => ref.read(cloudLockProvider).unlock(locked, password),
      ),
    );
    if (config == null || !mounted) return;
    await ref.read(cloudConfigStoreProvider).save(config);
    ref.invalidate(cloudConfigProvider);
    _say('The Cloud Library settings are back.');
  }

  Future<void> _chooseFile([String? path]) async {
    setState(() => _busy = true);
    try {
      final bytes = path != null ? File(path).readAsBytesSync() : await ref.read(backupPickerProvider).pickFile(context);
      if (bytes == null) return;
      final data = BackupData.decode(bytes);
      final songs = await (await ref.read(backupServiceProvider.future)).db.customSelect(
        'SELECT COUNT(*) AS c FROM songs',
      ).getSingle();
      var root = data.root.isNotEmpty && Directory(data.root).existsSync() ? data.root : null;
      if (!mounted) return;
      setState(() {
        _loaded = data;
        _root = root;
        _songsInLibrary = songs.read<int>('c');
      });
    } on BackupException catch (e) {
      _say(e.message);
    } catch (_) {
      _say("That file couldn't be opened.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseRoot() async {
    final dir = await ref.read(backupPickerProvider).pickFolder(context);
    if (dir != null && mounted) setState(() => _root = dir);
  }

  Future<void> _restore() async {
    final data = _loaded;
    if (data == null) return;
    setState(() => _busy = true);
    try {
      final service = await ref.read(backupServiceProvider.future);
      // On a phone set up afresh the folders are scanned first, so there are songs to match.
      final folders = await service.prepareFolders(data, newRoot: _root);
      if (!mounted) return;
      if (folders.toScan.isNotEmpty) {
        final n = folders.toScan.length;
        final books = folders.toScan.where((f) => f.books).length;
        final scan = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Scan $n folder${n == 1 ? '' : 's'} first?'),
            content: SingleChildScrollView(
              child: Text('The backup was made with these folders in the library'
                  '${books > 0 ? ' ($books of them for audiobooks)' : ''}:\n\n'
                  '${folders.toScan.map((f) => f.path).join('\n')}\n\n'
                  'Scanning adds their songs, leaving out what you had left out, so the restore can find them.'
                  '${folders.missing > 0 ? '\n\n${folders.missing} more ${folders.missing == 1 ? 'is' : 'are'} not on this phone.' : ''}'),
            ),
            actions: [
              TextButton(key: const Key('scan-skip'), onPressed: () => Navigator.pop(ctx, false), child: const Text('Skip')),
              FilledButton(key: const Key('scan-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Scan')),
            ],
          ),
        );
        if (!mounted) return;
        if (scan == true) await scanBackupFolders(context, ref, folders.toScan);
        if (!mounted) return;
      }
      final picks = <int, int>{};
      while (true) {
        final report = await service.restore(
          data,
          newRoot: _root,
          includeLyrics: _restoreLyrics,
          includeSettings: _restoreSettings,
          includeArt: _restoreArt,
          includeHistory: _restoreHistory,
          picks: picks,
        );
        // The lists and the look may have changed.
        ref.invalidate(settingsProvider);
        if (!mounted) return;
        final again = await showDialog<bool>(
          context: context,
          builder: (_) => RestoreReportDialog(report: report),
        );
        if (again != true || !mounted) break;
        // Match the ones that were not found by hand, then restore again (nothing is done twice).
        final chosen = await showMatchByHand(
          context,
          library: ref.read(libraryRepositoryProvider),
          data: data,
          indexes: report.notFoundIndexes,
        );
        if (chosen == null || chosen.isEmpty) break;
        picks.addAll(chosen);
      }
      final locked = data.cloudLocked;
      if (locked != null && mounted) await _restoreCloud(locked);
      if (mounted) setState(() => _loaded = null);
    } catch (_) {
      _say("The backup couldn't be put back.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _describe(BackupData d) {
    String n(int c, String one, [String? many]) => '$c ${c == 1 ? one : (many ?? '${one}s')}';
    return [
      n(d.playlists.length, 'playlist'),
      n(d.favorites, 'favorite'),
      n(d.withCounts, 'song with play counts', 'songs with play counts'),
      if (d.lyrics.isNotEmpty) n(d.lyrics.length, 'lyric'),
      if (d.leftOut > 0) n(d.leftOut, 'left-out folder or file', 'left-out folders and files'),
      if (d.settings.isNotEmpty) n(d.settings.length, 'setting'),
      if (d.prefs.isNotEmpty) 'Tube-oke and karaoke lists and settings',
      if (d.art.isNotEmpty) n(d.art.length, 'cover'),
      if (d.edited > 0) n(d.edited, 'edited song info', 'edited song infos'),
      if (d.playLog.isNotEmpty) n(d.playLog.length, 'play in the history', 'plays in the history'),
      if (d.books.isNotEmpty) n(d.books.length, 'audiobook file', 'audiobook files'),
      if (d.bookFolders.isNotEmpty) n(d.bookFolders.length, 'audiobook folder'),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loaded = _loaded;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and restore')),
      body: ReadableWidth(child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'A backup is a file with your playlists (also Tube-oke and karaoke ones), favorites, play and skip counts, song info you '
              'edited, the folders you left out, lyrics, album art and settings. It does not hold your music. '
              'Use it to move to another phone that has the same music.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Text('Back up', style: theme.textTheme.titleMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Playlists, favorites and counts'),
              subtitle: const Text(
                  'Also Tube-oke lists, karaoke playlists, play and skip counts, edited song info, audiobooks (and where you stopped) and the left-out list'),
              value: _activity,
              onChanged: (v) => setState(() => _activity = v),
            ),
            SwitchListTile(
              key: const Key('backup-history'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Include play history'),
              subtitle: const Text('Each song played, when and for how long (for Insights)'),
              value: _history,
              onChanged: (v) => setState(() => _history = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include lyrics'),
              value: _lyrics,
              onChanged: (v) => setState(() => _lyrics = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include album art'),
              subtitle: Text(ref.watch(backupArtSummaryProvider).maybeWhen(
                  data: (a) => a.count == 0
                      ? 'No covers found'
                      : '${a.count} cover${a.count == 1 ? '' : 's'}, about ${formatBytes(a.bytes, mbDecimals: 1)}',
                  orElse: () => 'Covers from the files and the art finder')),
              value: _art,
              onChanged: (v) => setState(() => _art = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include settings'),
              subtitle: const Text('Look, equalizer, crossfade... (never keys or pairing)'),
              value: _settings,
              onChanged: (v) => setState(() => _settings = v),
            ),
            if (ref.watch(cloudConfigProvider).valueOrNull case final c? when c.accessKeyId.isNotEmpty || c.publicUrl.isNotEmpty)
              SwitchListTile(
                key: const Key('backup-cloud'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Include Cloud Library keys'),
                subtitle: const Text('Locked with a password you choose now. Anyone with the file can try passwords, '
                    'so make it a good one; without it they cannot be restored.'),
                value: _cloud,
                onChanged: (v) => setState(() => _cloud = v),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('find-edited'),
                onPressed: _busy ? null : () => findEditedSongsAction(context, ref),
                child: const Text('Find songs I edited before'),
              ),
            ),
            Text(
              'Info you changed with Edit info before version 1.0.7 was not flagged, so a backup would miss it. '
              'This compares each song with the tags in its file and flags the ones that differ, so the backup '
              'carries them. It only reads; it changes nothing but that flag.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _makeBackup,
              icon: const Icon(Icons.save_alt_rounded),
              label: const Text('Back up to a file'),
            ),
            TextButton(
              key: const Key('lyrics-art-only'),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _activity = false;
                        _history = false;
                        _settings = false;
                        _lyrics = true;
                        _art = true;
                      }),
              child: const Text('Choose lyrics and album art only'),
            ),
            const SizedBox(height: 4),
            Text(
              'Songs you added with "Add songs" are copies kept inside the app, so a backup cannot '
              'bring those songs back (only what you did with them).',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (_copies > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('export-copies'),
                  onPressed: _busy ? null : _exportCopies,
                  icon: const Icon(Icons.drive_file_move_outline),
                  label: Text('Export $_copies copied song${_copies == 1 ? '' : 's'} to a folder'),
                ),
              ),
            OutlinedButton.icon(
              key: const Key('saved-backups'),
              onPressed: _busy ? null : _savedBackups,
              icon: const Icon(Icons.folder_copy_rounded),
              label: const Text('Saved backups'),
            ),
            const Divider(height: 40),
            Text('Restore from a backup', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'First add your music folder on this phone (Library > Add folder), so there are songs '
              'to match. Restoring only adds: nothing on this phone is deleted.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _chooseFile(),
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Choose a backup file'),
            ),
            if (loaded != null) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loaded.created.millisecondsSinceEpoch == 0
                            ? 'Backup'
                            : 'Backup of ${loaded.created.year}-${loaded.created.month.toString().padLeft(2, '0')}-${loaded.created.day.toString().padLeft(2, '0')}',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text('${loaded.songs.length} songs · ${_describe(loaded)}'),
                      const SizedBox(height: 12),
                      Text('Where is your music on this phone?', style: theme.textTheme.labelLarge),
                      const SizedBox(height: 2),
                      Text(
                        loaded.root.isEmpty ? '' : 'On the old phone it was in ${loaded.root}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(_root ?? 'Not chosen (songs are matched by their tags)',
                                key: const Key('restore-root'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis),
                          ),
                          TextButton(onPressed: _busy ? null : _chooseRoot, child: const Text('Choose')),
                        ],
                      ),
                      if (loaded.lyrics.isNotEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('Lyrics'),
                          value: _restoreLyrics,
                          onChanged: (v) => setState(() => _restoreLyrics = v ?? true),
                        ),
                      if (loaded.art.isNotEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text('Album art (${loaded.art.length} covers)'),
                          subtitle: const Text('Only for albums that have no picture here yet'),
                          value: _restoreArt,
                          onChanged: (v) => setState(() => _restoreArt = v ?? true),
                        ),
                      if (loaded.playLog.isNotEmpty)
                        CheckboxListTile(
                          key: const Key('restore-history'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text('Play history (${loaded.playLog.length} plays)'),
                          subtitle: const Text('Plays already in the history here are not added again'),
                          value: _restoreHistory,
                          onChanged: (v) => setState(() => _restoreHistory = v ?? true),
                        ),
                      if (loaded.settings.isNotEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('Settings'),
                          value: _restoreSettings,
                          onChanged: (v) => setState(() => _restoreSettings = v ?? true),
                        ),
                      if (_songsInLibrary == 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'This phone has no songs yet. Add your music folder first, or nothing can '
                            'be matched.',
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                          ),
                        ),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const Key('restore-button'),
                        onPressed: _busy ? null : _restore,
                        child: const Text('Restore'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
            const Divider(height: 40),
            Text('Ambience', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Your sound files, mixes, volumes, pictures, credits, banners and bedtime schedule, in one file of their own '
              '(it can be large). Restoring adds what this phone lacks and replaces nothing.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('ambience-backup'),
                  onPressed: _busy ? null : _backUpAmbience,
                  icon: const Icon(Icons.save_alt_rounded),
                  label: const Text('Back up Ambience'),
                ),
                OutlinedButton.icon(
                  key: const Key('ambience-restore'),
                  onPressed: _busy ? null : () => _restoreAmbience(),
                  icon: const Icon(Icons.settings_backup_restore_rounded),
                  label: const Text('Restore Ambience'),
                ),
              ],
            ),
          ],
        ),
      )),
    );
  }
}

/// What a restore did, and which songs could not be found.
class RestoreReportDialog extends StatelessWidget {
  const RestoreReportDialog({super.key, required this.report});

  final RestoreReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String label, int n, {Color? color}) => n == 0
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                Text('$n', style: theme.textTheme.titleSmall?.copyWith(color: color)),
              ],
            ),
          );
    final r = report;
    return AlertDialog(
      title: const Text('Restored'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row('Songs in the backup', r.songsInBackup),
              row('Found by their place', r.byPath, color: theme.colorScheme.primary),
              row('Found by their tags', r.byTags, color: theme.colorScheme.primary),
              row('Found by title and artist only', r.looseMatches),
              row('Matched by hand', r.picked, color: theme.colorScheme.primary),
              row('Not found on this phone', r.notFound.length, color: theme.colorScheme.error),
              const Divider(),
              row('Playlists made', r.playlistsCreated),
              row('Playlists merged into yours', r.playlistsMerged),
              row('Songs added to playlists', r.playlistSongsAdded),
              row('Favorites set', r.favoritesSet),
              row('Songs with play or skip counts', r.countsRestored),
              row('Left-out folders and files', r.leftOutAdded),
              row('Lyrics added', r.lyricsAdded),
              row('Plays added to the history', r.historyAdded),
              row('Audiobooks marked (with their place)', r.booksRestored),
              row('Audiobook folders remembered again', r.bookFoldersAdded),
              row('Album covers added', r.artRestored),
              row('Song info changed (edited by hand)', r.infoRestored),
              row('Tube-oke and karaoke lists added to', r.listsRestored),
              row('Settings applied', r.settingsApplied),
              if (r.bookFoldersMissing.isNotEmpty) ...[
                const Divider(),
                Text('Audiobook folders not on this phone:', style: theme.textTheme.labelLarge),
                for (final f in r.bookFoldersMissing.take(8)) Text(f, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Text(
                  'Add them where they are now (Library > + > Add audiobook folder); the books keep their place.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              if (r.notFound.isNotEmpty) ...[
                const Divider(),
                Text('Not found:', style: theme.textTheme.labelLarge),
                for (final n in r.notFound.take(15))
                  Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (r.notFound.length > 15) Text('…and ${r.notFound.length - 15} more.'),
                const SizedBox(height: 6),
                Text(
                  'Add them to this phone (or tell me where the music is) and restore again: '
                  'what is already done is not repeated.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (r.notFoundIndexes.isNotEmpty)
          TextButton(
            key: const Key('match-by-hand'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Match by hand'),
          ),
        FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('OK')),
      ],
    );
  }
}

/// A new password, typed twice.
class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _first = TextEditingController();
  final _again = TextEditingController();

  @override
  void dispose() {
    _first.dispose();
    _again.dispose();
    super.dispose();
  }

  String? get _problem {
    if (_first.text.length < cloudPasswordLeast) return 'At least $cloudPasswordLeast characters';
    return _again.text == _first.text ? null : 'The two are not the same';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Password for the cloud keys'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('cloud-password'),
                controller: _first,
                obscureText: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              TextField(
                key: const Key('cloud-password-again'),
                controller: _again,
                obscureText: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: 'Again', helperText: _problem),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            key: const Key('cloud-password-ok'),
            onPressed: _problem == null ? () => Navigator.pop(context, _first.text) : null,
            child: const Text('Lock'),
          ),
        ],
      );
}

/// Asks for the password until it opens the settings, or the owner skips.
class _UnlockDialog extends StatefulWidget {
  const _UnlockDialog({required this.replaces, required this.unlock});

  /// This phone has cloud settings already.
  final bool replaces;
  final Future<CloudConfig> Function(String password) unlock;

  @override
  State<_UnlockDialog> createState() => _UnlockDialogState();
}

class _UnlockDialogState extends State<_UnlockDialog> {
  final _password = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final config = await widget.unlock(_password.text);
      if (mounted) Navigator.pop(context, config);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = e is CloudLockException ? e.message : "They couldn't be opened.";
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Cloud Library keys'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('This backup holds Cloud Library settings. Enter their password to put them back'
                  '${widget.replaces ? '; they replace the ones on this phone' : ''}.'),
              TextField(
                key: const Key('cloud-unlock'),
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(labelText: 'Password', errorText: _problem, errorMaxLines: 3),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
            ],
          ),
        ),
        actions: [
          TextButton(key: const Key('cloud-unlock-skip'), onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Skip')),
          FilledButton(key: const Key('cloud-unlock-ok'), onPressed: _busy ? null : _open, child: const Text('Restore')),
        ],
      );
}

