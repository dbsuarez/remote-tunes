import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/backup/backup_screen.dart';
import 'package:remote_tunes/features/cloud/cloud_config_store.dart';
import 'package:remote_tunes/features/library/import_service.dart';
import 'package:remote_tunes/features/library/metadata_extractor.dart';
import 'package:remote_tunes/providers/library_providers.dart';
import 'package:remote_tunes/providers/providers.dart';
import 'package:remote_tunes/features/backup/backup_models.dart';
import 'package:remote_tunes/features/backup/cloud_lock.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';

class _NoTags implements MetadataExtractor {
  @override
  Future<ExtractedMetadata> extract(String path) async => throw UnimplementedError();
}

/// Locks with few rounds and on the test's own thread.
class _Quick extends CloudLock {
  const _Quick();
  @override
  Future<Map<String, dynamic>> lock(CloudConfig config, String password) => lockCloudConfig(config, password, rounds: 10);
  @override
  Future<CloudConfig> unlock(Map<String, dynamic> locked, String password) => unlockCloudConfig(locked, password);
}

class _Store implements CloudConfigStore {
  _Store(this.value);
  CloudConfig value;
  @override
  Future<CloudConfig> load() async => value;
  @override
  Future<void> save(CloudConfig c) async => value = c;
  @override
  Future<void> clearKeys() async {}
  @override
  Future<void> clear() async {}
}

class _Picker implements BackupPicker {
  Uint8List? saved;
  @override
  Future<bool> save(BuildContext context, String fileName, Uint8List bytes) async {
    saved = bytes;
    return true;
  }

  @override
  Future<Uint8List?> pickFile(BuildContext context) async => saved;
  @override
  Future<String?> pickFolder(BuildContext context) async => null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const config = CloudConfig(
      accountId: 'acc123', bucket: 'my-music', publicUrl: 'https://pub-abc.r2.dev', accessKeyId: 'KEYID-xyz', secretKey: 'SECRET-very-long');

  // Few rounds keep the tests quick; the app uses many.
  Future<Map<String, dynamic>> lock([String password = 'correct horse']) => lockCloudConfig(config, password, rounds: 1000);

  test('what is locked opens with the password, and only with it', () async {
    final locked = await lock();
    final back = await unlockCloudConfig(Map<String, dynamic>.from(jsonDecode(jsonEncode(locked)) as Map), 'correct horse');
    expect((back.accountId, back.bucket, back.publicUrl, back.accessKeyId, back.secretKey),
        ('acc123', 'my-music', 'https://pub-abc.r2.dev', 'KEYID-xyz', 'SECRET-very-long'));
    await expectLater(unlockCloudConfig(locked, 'correct hors'),
        throwsA(isA<CloudLockException>().having((e) => e.message, 'message', contains("doesn't open"))));
  });

  test('nothing in the block or the backup can be read without it, and no two blocks are alike', () async {
    final first = await lock();
    final second = await lock();
    expect(first['data'], isNot(second['data']));
    expect(first['salt'], isNot(second['salt']));
    final data = BackupData(created: DateTime(2026), cloudLocked: first);
    final text = jsonEncode(data.toJson());
    for (final secret in ['acc123', 'my-music', 'pub-abc', 'KEYID-xyz', 'SECRET-very-long', 'correct horse']) {
      expect(text, isNot(contains(secret)));
      expect(utf8.decode(base64Decode(first['data'] as String), allowMalformed: true), isNot(contains(secret)));
    }
    expect(BackupData.decode(data.encode()).cloudLocked, first);
    expect(BackupData.decode(BackupData(created: DateTime(2026)).encode()).cloudLocked, isNull);
  });

  group('on the Backup screen', () {
    late AppDatabase db;
    late _Store store;
    late _Picker picker;
    late Directory dir;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      store = _Store(config);
      picker = _Picker();
      dir = Directory.systemTemp.createTempSync('rt_cloudbk');
    });
    tearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cloudConfigStoreProvider.overrideWithValue(store),
          cloudLockProvider.overrideWithValue(const _Quick()),
          backupPickerProvider.overrideWithValue(picker),
          importServiceProvider.overrideWith((ref) async => LibraryImportService(
                library: LibraryRepository(db),
                extractor: _NoTags(),
                libraryDir: Directory('${dir.path}/library'),
                artDir: Directory('${dir.path}/art'),
                exclusions: MemoryExclusionStore(),
              )),
        ],
        child: const MaterialApp(home: BackupScreen()),
      ));
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    testWidgets('off from the start: the backup holds nothing of the cloud', (tester) async {
      await open(tester);
      await settle(tester);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('backup-cloud'))).value, isFalse);
      await tester.tap(find.text('Back up to a file'));
      await settle(tester);
      expect(BackupData.decode(picker.saved!).cloudLocked, isNull);
    });

    testWidgets('switched on it asks for a password, and a restore asks for it again', (tester) async {
      await open(tester);
      await settle(tester);
      await tester.tap(find.byKey(const Key('backup-cloud')));
      await tester.pump();
      await tester.tap(find.text('Back up to a file'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('cloud-password')), 'correct horse');
      await tester.enterText(find.byKey(const Key('cloud-password-again')), 'correct hors');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const Key('cloud-password-ok'))).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('cloud-password-again')), 'correct horse');
      await tester.pump();
      await tester.tap(find.byKey(const Key('cloud-password-ok')));
      await settle(tester);
      expect(BackupData.decode(picker.saved!).cloudLocked, isNotNull);
      await tester.tap(find.text('OK'));
      await settle(tester);

      store.value = const CloudConfig();
      await tester.tap(find.text('Choose a backup file'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('restore-button')));
      await settle(tester);
      await tester.tap(find.text('OK'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('cloud-unlock')), 'wrong password');
      await tester.tap(find.byKey(const Key('cloud-unlock-ok')));
      await settle(tester);
      expect(find.textContaining("doesn't open"), findsOneWidget);
      expect(store.value.secretKey, isEmpty);
      await tester.enterText(find.byKey(const Key('cloud-unlock')), 'correct horse');
      await tester.tap(find.byKey(const Key('cloud-unlock-ok')));
      await settle(tester);
      expect(store.value.secretKey, 'SECRET-very-long');
      expect(find.text('The Cloud Library settings are back.'), findsOneWidget);
    });
  });

  test('a short password is refused, and a changed or silly block is not opened', () async {
    await expectLater(lockCloudConfig(config, 'short'), throwsA(isA<CloudLockException>()));
    final locked = await lock();
    final data = base64Decode(locked['data'] as String);
    data[0] ^= 1;
    await expectLater(unlockCloudConfig({...locked, 'data': base64Encode(data)}, 'correct horse'), throwsA(isA<CloudLockException>()));
    await expectLater(unlockCloudConfig({...locked, 'rounds': 999999999}, 'correct horse'),
        throwsA(isA<CloudLockException>().having((e) => e.message, 'message', contains('damaged'))));
    await expectLater(unlockCloudConfig({'v': 2}, 'correct horse'), throwsA(isA<CloudLockException>()));
  });
}
