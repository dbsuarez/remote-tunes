/// What the offline studio needs from the browser, as small interfaces so the logic can be tested without one: a place to keep
/// things between visits ([LocalStore]), and a way to open folders of songs and remember them ([LocalFolderAccess]). The web
/// page provides the real ones (IndexedDB and the File System Access API); tests use the memory ones.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cloud/cloud_pickers.dart' show LocalSongFile;

/// Keeps values between visits. A value is a String (edits, covers) or something only the browser understands (a folder handle).
abstract class LocalStore {
  Future<Object?> get(String key);
  Future<void> put(String key, Object value);
  Future<void> delete(String key);

  /// Every key that starts with [prefix].
  Future<List<String>> keys(String prefix);
}

class MemoryLocalStore implements LocalStore {
  final _m = <String, Object>{};

  @override
  Future<Object?> get(String key) async => _m[key];

  @override
  Future<void> put(String key, Object value) async => _m[key] = value;

  @override
  Future<void> delete(String key) async => _m.remove(key);

  @override
  Future<List<String>> keys(String prefix) async => [for (final k in _m.keys) if (k.startsWith(prefix)) k];
}

/// A folder the browser was allowed to read and that is remembered, to open again next time.
class SavedFolder {
  const SavedFolder({required this.id, required this.name});

  final String id;
  final String name;
}

/// The songs found in a folder.
class LocalFolderScan {
  const LocalFolderScan({required this.name, required this.files});

  final String name;
  final List<LocalSongFile> files;
}

abstract class LocalFolderAccess {
  /// The folders remembered from earlier visits.
  Future<List<SavedFolder>> saved();

  /// Asks for a folder (the browser's chooser), remembers it, and lists its songs. Null if nothing was chosen.
  Future<LocalFolderScan?> pick();

  /// Opens a remembered folder again. The browser may ask for permission again, so asking ([prompt]) must come from a tap; with
  /// [prompt] false it opens only if the browser still allows it, without asking. Null if it is not allowed or gone.
  Future<LocalFolderScan?> open(SavedFolder folder, {bool prompt = true});

  Future<void> forget(SavedFolder folder);
}

/// Whether the studio opened on the offline side last time (read when the page starts, so it opens on the right side at once).
final studioOfflineStartProvider = Provider<bool>((ref) => false);

/// Remembers which side the studio is on, for the next visit.
final studioOfflineSaveProvider = Provider<void Function(bool offline)>((ref) => (_) {});

/// Where the offline studio keeps edits, covers and which folders to open (memory unless the page provides a real one).
final localStoreProvider = Provider<LocalStore>((ref) => MemoryLocalStore());

/// Opens and remembers folders (null where the browser cannot: then songs are picked each time).
final localFolderAccessProvider = Provider<LocalFolderAccess?>((ref) => null);

/// Makes an address the page can show a picture from (the web page makes a `blob:` one).
final localCoverUrlProvider = Provider<String Function(Uint8List bytes, String mime)>((ref) => (b, m) => 'blob:cover/${b.length}');
