import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/settings_repository.dart';
import 'package:remote_tunes/features/backup/backup_files.dart';
import 'package:remote_tunes/features/backup/backup_models.dart';
import 'package:remote_tunes/features/backup/backup_service.dart';
import 'package:remote_tunes/features/library/folder_browser.dart';
import 'package:remote_tunes/features/library/import_service.dart';
import 'package:remote_tunes/providers/providers.dart';

class _Allowed extends FileAccess {
  @override
  Future<bool> canWriteAll() async => true;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('rt_saved'));
  tearDown(() => dir.deleteSync(recursive: true));

  File make(String name, {int days = 0}) {
    final f = File(p.join(dir.path, name))..writeAsBytesSync(List.filled(2000, 1));
    f.setLastModifiedSync(DateTime(2026, 11, 1).add(Duration(days: days)));
    return f;
  }

  test('only backups are listed, the newest first', () {
    make('RemoteTunes-2026-11-01.rtbackup');
    make('RemoteTunes-Ambience-2026-11-03.rtambience', days: 2);
    make('notes.txt', days: 3);
    Directory(p.join(dir.path, 'inside')).createSync();
    expect(backupFilesIn(dir.path).map((f) => f.name),
        ['RemoteTunes-Ambience-2026-11-03.rtambience', 'RemoteTunes-2026-11-01.rtbackup']);
  });

  test('renaming keeps the type and never replaces another file', () {
    final a = make('a.rtbackup');
    make('b.rtbackup');
    expect(() => renameBackup(a.path, 'b'), throwsFormatException);
    expect(() => renameBackup(a.path, '../up'), throwsFormatException);
    expect(() => renameBackup(a.path, '  '), throwsFormatException);
    final to = renameBackup(a.path, 'before the trip');
    expect(p.basename(to), 'before the trip.rtbackup');
    expect(File(to).existsSync(), isTrue);
    expect(renameBackup(to, 'before the trip.rtbackup'), to);
  });

  testWidgets('the screen lists, renames, deletes and picks one to restore', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await SettingsRepository(db).writeValue(backupFolderKey, dir.path);
    make('old.rtbackup');
    make('new.rtbackup', days: 1);
    String? chosen;
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), fileAccessProvider.overrideWithValue(_Allowed())],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen =
                await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const BackupFilesScreen())),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.text('go'));
    await settle();
    expect(find.text(dir.path), findsOneWidget);
    expect(find.textContaining('Library · 2026-11-02'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup-menu-old.rtbackup')));
    await settle();
    await tester.tap(find.text('Rename'));
    await settle();
    await tester.enterText(find.byKey(const Key('backup-name')), 'keep');
    await tester.tap(find.byKey(const Key('backup-name-save')));
    await settle();
    expect(find.text('keep.rtbackup'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup-menu-keep.rtbackup')));
    await settle();
    await tester.tap(find.text('Delete'));
    await settle();
    await tester.tap(find.byKey(const Key('backup-delete-yes')));
    await settle();
    expect(find.text('keep.rtbackup'), findsNothing);
    expect(File(p.join(dir.path, 'keep.rtbackup')).existsSync(), isFalse);
    await tester.tap(find.text('new.rtbackup'));
    await settle();
    expect(chosen, p.join(dir.path, 'new.rtbackup'));
  });

  group('folders come back with a restore', () {
    late AppDatabase db;
    late MemoryMusicFoldersStore folders;
    late MemoryExclusionStore out;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      folders = MemoryMusicFoldersStore();
      out = MemoryExclusionStore();
    });
    tearDown(() => db.close());

    BackupService service() => BackupService(
        db: db, settings: SettingsRepository(db), exclusions: out, folders: folders, copiedSongsDir: '/app/library');

    test('the backup holds them, and an older one still gives its audiobook folders', () async {
      folders.folders = [const MusicFolder(path: '/sd/Music'), const MusicFolder(path: '/sd/Books', audiobooks: true)];
      final data = BackupData.decode((await service().create()).encode());
      expect(data.musicFolders, [(path: '/sd/Music', books: false), (path: '/sd/Books', books: true)]);
      final old = BackupData.decode(BackupData(created: DateTime.now(), bookFolders: const ['/sd/Books']).encode());
      expect(old.musicFolders, [(path: '/sd/Books', books: true)]);
    });

    test('those on this phone and not yet added are offered, audiobooks first, left-out ones kept out', () async {
      final data = BackupData(
        created: DateTime.now(),
        root: '/old/Music',
        leftOutRelative: const ['Podcasts'],
        leftOutAbsolute: const ['/sd/ringtones'],
        musicFolders: const [
          (path: '/old/Music', books: false),
          (path: '/sd/Books', books: true),
          (path: '/sd/Have', books: false),
          (path: '/sd/Gone', books: false),
        ],
      );
      folders.folders = [const MusicFolder(path: '/sd/Have')];
      final r = await service().prepareFolders(data,
          newRoot: '/new/Music', exists: (path) => {'/new/Music', '/sd/Books', '/sd/Have'}.contains(path));
      expect(r.toScan, [(path: '/sd/Books', books: true), (path: '/new/Music', books: false)]);
      expect(r.missing, 1);
      expect(out.paths, {'/new/Music/Podcasts', '/sd/ringtones'});
    });
  });
}
