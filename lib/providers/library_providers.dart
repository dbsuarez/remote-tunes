import '../features/library/settings_exclusion_store.dart';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/permissions.dart';
import '../data/repositories/library_repository.dart';
import '../data/repositories/recent_urls_repository.dart';
import '../features/library/import_service.dart';
import '../features/library/loudness_meter.dart';
import '../features/library/metadata_extractor.dart';
import '../features/library/song_lookup.dart';
import '../features/player/lyrics_service.dart';
import 'providers.dart';

/// Looks up and remembers lyrics (Player side). Honors the Settings switch.
final lyricsServiceProvider = Provider<LyricsService>((ref) {
  final db = ref.watch(databaseProvider);
  return LyricsService(
    library: ref.watch(libraryRepositoryProvider),
    db: db,
    isEnabled: () async => (await ref.read(settingsRepositoryProvider).load()).lyricsEnabled,
  );
});

/// Looks up one song (details, cover, lyrics) from Edit info, on request.
final songLookupProvider = Provider<SongLookupService>((ref) {
  return SongLookup(
    db: ref.watch(databaseProvider),
    lyrics: ref.watch(lyricsServiceProvider),
    artDir: () async => Directory(p.join((await getApplicationDocumentsDirectory()).path, 'art')),
  );
});

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(ref.watch(databaseProvider));
});

final recentUrlsRepositoryProvider = Provider<RecentUrlsRepository>((ref) {
  return RecentUrlsRepository(ref.watch(databaseProvider));
});

/// Reads the tags of a file.
final metadataExtractorProvider = Provider<MetadataExtractor>((ref) => AudioMetadataExtractor());

/// Measures how loud a song is (for Replay Gain, where the file has no tag).
final loudnessMeterProvider = Provider<LoudnessMeter>((ref) => AndroidLoudnessMeter());

/// Imports into `<app documents>/library` (copies) and `<app documents>/art`.
final importServiceProvider = FutureProvider<LibraryImportService>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return LibraryImportService(
    library: ref.watch(libraryRepositoryProvider),
    extractor: AudioMetadataExtractor(),
    libraryDir: Directory(p.join(docs.path, 'library')),
    artDir: Directory(p.join(docs.path, 'art')),
    exclusions: SettingsExclusionStore(ref.watch(settingsRepositoryProvider)),
    folders: SettingsMusicFoldersStore(ref.watch(settingsRepositoryProvider)),
  );
});

/// Overridable in tests (the real one needs the Android plugin).
final permissionsProvider =
    Provider<AppPermissions>((ref) => PermissionHandlerPermissions());
