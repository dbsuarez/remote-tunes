/// The browser side of the offline studio: IndexedDB to keep things between visits, and the File System Access API (Chrome, Edge)
/// to open a folder and remember it. Everything here is only called from the web page.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../features/cloud/cloud_pickers.dart';
import 'studio/local_access.dart';

const _audioExts = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav', 'oga', 'weba', 'm4b'};

/// Whether this browser can open a folder and keep the permission for it.
bool get canRememberFolders => (web.window as JSObject).has('showDirectoryPicker');

/// Turns a browser request into a future.
Future<JSAny?> _request(web.IDBRequest r) {
  final c = Completer<JSAny?>();
  r.onsuccess = ((web.Event _) => c.complete(r.result)).toJS;
  r.onerror = ((web.Event _) => c.completeError(StateError('The browser storage said no.'))).toJS;
  return c.future;
}

class IdbLocalStore implements LocalStore {
  static const _name = 'remotetunes-local';
  static const _table = 'kv';
  Future<web.IDBDatabase>? _db;

  Future<web.IDBDatabase> _open() => _db ??= () {
        final c = Completer<web.IDBDatabase>();
        final req = web.window.indexedDB.open(_name, 1);
        req.onupgradeneeded = ((web.Event _) => (req.result as web.IDBDatabase).createObjectStore(_table)).toJS;
        req.onsuccess = ((web.Event _) => c.complete(req.result as web.IDBDatabase)).toJS;
        req.onerror = ((web.Event _) => c.completeError(StateError('The browser storage could not be opened.'))).toJS;
        return c.future;
      }();

  Future<web.IDBObjectStore> _store(bool write) async => (await _open()).transaction(_table.toJS, write ? 'readwrite' : 'readonly').objectStore(_table);

  @override
  Future<Object?> get(String key) async {
    final v = await _request((await _store(false)).get(key.toJS));
    if (v == null || v.isUndefined || v.isNull) return null;
    return v.isA<JSString>() ? (v as JSString).toDart : v;
  }

  @override
  Future<void> put(String key, Object value) async {
    final v = value is String ? value.toJS : value as JSAny;
    await _request((await _store(true)).put(v, key.toJS));
  }

  @override
  Future<void> delete(String key) async {
    await _request((await _store(true)).delete(key.toJS));
  }

  @override
  Future<List<String>> keys(String prefix) async {
    final all = await _request((await _store(false)).getAllKeys());
    if (all == null || !all.isA<JSArray>()) return const [];
    return [for (final k in (all as JSArray<JSAny?>).toDart) if (k.isA<JSString>() && (k as JSString).toDart.startsWith(prefix)) k.toDart];
  }
}

/// Opens folders with the browser's own chooser and keeps their handles in [store], to open again on the next visit.
class WebFolderAccess implements LocalFolderAccess {
  WebFolderAccess(this.store);

  final LocalStore store;

  static const _readOnly = {'mode': 'read'};

  @override
  Future<List<SavedFolder>> saved() async {
    final out = <SavedFolder>[];
    for (final k in await store.keys('folder-name/')) {
      final name = await store.get(k);
      if (name is String) out.add(SavedFolder(id: k.substring('folder-name/'.length), name: name));
    }
    return out;
  }

  @override
  Future<LocalFolderScan?> pick() async {
    final JSObject handle;
    try {
      final r = (web.window as JSObject).callMethod<JSPromise<JSObject>>('showDirectoryPicker'.toJS, _readOnly.jsify());
      handle = await r.toDart;
    } catch (_) {
      return null; // closed without choosing
    }
    final name = (handle.getProperty('name'.toJS) as JSString).toDart;
    // The same folder again keeps its place; a new one is added.
    var id = 'f${DateTime.now().millisecondsSinceEpoch}';
    for (final f in await saved()) {
      final old = await store.get('folder/${f.id}');
      if (old != null && old is! String) {
        try {
          final same = await (old as JSObject).callMethod<JSPromise<JSBoolean>>('isSameEntry'.toJS, handle).toDart;
          if (same.toDart) id = f.id;
        } catch (_) {}
      }
    }
    await store.put('folder/$id', handle);
    await store.put('folder-name/$id', name);
    return LocalFolderScan(name: name, files: await _scan(handle));
  }

  @override
  Future<LocalFolderScan?> open(SavedFolder folder, {bool prompt = true}) async {
    final stored = await store.get('folder/${folder.id}');
    if (stored == null || stored is String) return null;
    final handle = stored as JSObject;
    try {
      var state = (await handle.callMethod<JSPromise<JSString>>('queryPermission'.toJS, _readOnly.jsify()).toDart).toDart;
      if (state != 'granted' && prompt) {
        state = (await handle.callMethod<JSPromise<JSString>>('requestPermission'.toJS, _readOnly.jsify()).toDart).toDart;
      }
      if (state != 'granted') return null;
      return LocalFolderScan(name: folder.name, files: await _scan(handle));
    } catch (_) {
      return null; // the folder is gone or not allowed
    }
  }

  @override
  Future<void> forget(SavedFolder folder) async {
    await store.delete('folder/${folder.id}');
    await store.delete('folder-name/${folder.id}');
  }

  /// Every song in the folder and the folders in it (not hidden ones), each as a `blob:` address that reads only when played.
  Future<List<LocalSongFile>> _scan(JSObject dir, [String path = '', int depth = 0]) async {
    final out = <LocalSongFile>[];
    if (depth > 8) return out;
    final it = dir.callMethod<JSObject>('values'.toJS);
    while (true) {
      final step = await it.callMethod<JSPromise<JSObject>>('next'.toJS).toDart;
      if ((step.getProperty('done'.toJS) as JSBoolean).toDart) break;
      final entry = step.getProperty('value'.toJS) as JSObject;
      final name = (entry.getProperty('name'.toJS) as JSString).toDart;
      final kind = (entry.getProperty('kind'.toJS) as JSString).toDart;
      if (name.startsWith('.')) continue;
      if (kind == 'directory') {
        out.addAll(await _scan(entry, path.isEmpty ? name : '$path/$name', depth + 1));
      } else {
        final dot = name.lastIndexOf('.');
        if (dot <= 0 || !_audioExts.contains(name.substring(dot + 1).toLowerCase())) continue;
        try {
          final file = await entry.callMethod<JSPromise<web.File>>('getFile'.toJS).toDart;
          out.add(fileToLocalSong(file, folder: path));
        } catch (_) {}
      }
    }
    return out;
  }
}

/// A browser file as a song file: its own address, and a way to read a slice of it.
LocalSongFile fileToLocalSong(web.File f, {String folder = ''}) => LocalSongFile(
      name: f.name,
      url: web.URL.createObjectURL(f),
      folder: folder,
      size: f.size,
      modified: f.lastModified,
      read: (start, end) async {
        final buffer = await f.slice(start, end).arrayBuffer().toDart;
        return buffer.toDart.asUint8List();
      },
    );

/// An address for a picture's bytes.
String coverObjectUrl(Uint8List bytes, String mime) => web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime)));
