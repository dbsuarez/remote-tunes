/// The kept party collages, for looking after them (the *Party photos* screen): each party's folder in RemoteTunes/Party photos
/// with its photos, a small picture of each (made once and kept in the hidden .thumbs folder, made again only when its photo
/// changes), the photos hidden from the guests' page (kept in .hidden.txt), deleting, and taking away the old ones as the
/// owner chose (*Keep the photos for*: forever at first).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'party_photos.dart' show partyPhotosFolder, PartyPhotoBook;

/// How long the kept photos stay: forever, the last 10 parties, or 3 months. Older ones go when a party starts.
enum PhotoKeep {
  forever('Forever'),
  last10('Last 10 parties'),
  months3('3 months');

  const PhotoKeep(this.label);
  final String label;
}

const photoKeepKey = 'party_photos_keep';

Future<PhotoKeep> photoKeep() async {
  try {
    return PhotoKeep.values.asNameMap()[(await SharedPreferences.getInstance()).getString(photoKeepKey)] ?? PhotoKeep.forever;
  } catch (_) {
    return PhotoKeep.forever;
  }
}

Future<void> setPhotoKeep(PhotoKeep k) async {
  try {
    await (await SharedPreferences.getInstance()).setString(photoKeepKey, k.name);
  } catch (_) {}
}

/// A kept collage: [file] is its path in the folder of photos ("2026-12-14 20-05/....jpg", or only the name for one from before
/// the folders).
class KeptPhoto {
  KeptPhoto({required this.file, required this.path, required this.bytes, required this.changed});

  final String file;
  final String path;
  final int bytes;
  final DateTime changed;

  String get title => PartyPhotoBook.titleOf(file.split('/').last);
}

/// One party's kept collages ([folder] null: the loose ones from before the folders).
class KeptParty {
  KeptParty({required this.folder, required this.at, required this.photos});

  final String? folder;
  final DateTime? at;
  final List<KeptPhoto> photos;

  int get bytes => photos.fold(0, (a, p) => a + p.bytes);
}

/// Makes a small copy of a collage (on another thread).
Uint8List? smallCopy(Uint8List jpg) {
  try {
    final p = img.decodeJpg(jpg);
    if (p == null) return null;
    return img.encodeJpg(img.copyResize(p, width: PartyPhotoStore.thumbWidth, interpolation: img.Interpolation.average), quality: 75);
  } catch (_) {
    return null;
  }
}

class PartyPhotoStore {
  PartyPhotoStore._(this.root);

  /// The one store of a folder (the screen and the guests' page share what is hidden).
  factory PartyPhotoStore.at([String root = partyPhotosFolder]) => _all.putIfAbsent(root, () => PartyPhotoStore._(root));
  static final _all = <String, PartyPhotoStore>{};

  final String root;

  static const thumbWidth = 360;
  static const _thumbs = '.thumbs';
  static const _hiddenFile = '.hidden.txt';

  /// Told when photos are hidden, shown or deleted (the guests' page asks again).
  final changes = ValueNotifier<int>(0);

  Set<String>? _hidden;

  static final _stamp = RegExp(r'^(\d{4})-(\d\d)-(\d\d) (\d\d)-(\d\d)');
  static bool _jpg(String name) => RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name);

  static DateTime? whenOf(String folder) {
    final m = _stamp.firstMatch(folder);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i)!);
    return DateTime(g(1), g(2), g(3), g(4), g(5));
  }

  /// Every party with kept photos, the latest first (the loose ones last), and each party's photos in the order they were taken.
  Future<List<KeptParty>> parties() async {
    final dir = Directory(root);
    if (!await dir.exists()) return const [];
    final folders = <String>[];
    final loose = <KeptPhoto>[];
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.startsWith('.')) continue;
        if (e is Directory) folders.add(name);
        if (e is File && _jpg(name)) loose.add(await _photo(e, name));
      }
    } on FileSystemException {
      return const [];
    }
    folders.sort((a, b) => b.compareTo(a));
    final out = <KeptParty>[];
    for (final f in folders) {
      final photos = <KeptPhoto>[];
      try {
        await for (final e in Directory('$root/$f').list(followLinks: false)) {
          final name = e.uri.pathSegments.last;
          if (e is File && _jpg(name)) photos.add(await _photo(e, '$f/$name'));
        }
      } on FileSystemException {
        continue;
      }
      if (photos.isEmpty) continue;
      photos.sort((a, b) => a.file.compareTo(b.file));
      out.add(KeptParty(folder: f, at: whenOf(f), photos: photos));
    }
    if (loose.isNotEmpty) {
      loose.sort((a, b) => a.file.compareTo(b.file));
      out.add(KeptParty(folder: null, at: null, photos: loose));
    }
    return out;
  }

  Future<KeptPhoto> _photo(File f, String file) async {
    final s = await f.stat();
    return KeptPhoto(file: file, path: f.path, bytes: s.size, changed: s.modified);
  }

  // --- The small pictures. ---

  final _making = <String, Future<File?>>{};
  Future<void> _queue = Future.value();

  /// The small picture of [p]: the kept one, or made now (one at a time, away from the screen) and kept.
  Future<File?> thumb(KeptPhoto p) => _making[p.file] ??= _thumb(p).whenComplete(() {
        _making.remove(p.file);
      });

  Future<File?> _thumb(KeptPhoto p) async {
    final t = File('$root/$_thumbs/${p.file}');
    try {
      // A small picture carries its photo's time: another time means the photo was changed since.
      if (await t.exists() && _sameTime(await t.lastModified(), p.changed)) return t;
    } catch (_) {}
    final done = Completer<File?>();
    _queue = _queue.then((_) async {
      try {
        final small = await compute(smallCopy, await File(p.path).readAsBytes());
        if (small == null) return done.complete(null);
        await t.parent.create(recursive: true);
        // Gallery apps leave this folder alone.
        final hide = File('$root/$_thumbs/.nomedia');
        if (!await hide.exists()) await hide.writeAsString('');
        await t.writeAsBytes(small, flush: true);
        await t.setLastModified(p.changed);
        done.complete(t);
      } catch (_) {
        done.complete(null);
      }
    });
    return done.future;
  }

  static bool _sameTime(DateTime a, DateTime b) => a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

  // --- Hidden from the guests. ---

  Future<Set<String>> hidden() async {
    if (_hidden != null) return _hidden!;
    try {
      final f = File('$root/$_hiddenFile');
      _hidden = await f.exists() ? (await f.readAsLines()).map((l) => l.trim()).where((l) => l.isNotEmpty).toSet() : <String>{};
    } catch (_) {
      _hidden = <String>{};
    }
    return _hidden!;
  }

  /// Whether the guests' page leaves [file] out (known once [hidden] was read: the guests' page reads it as the party starts).
  bool isHidden(String? file) => file != null && (_hidden?.contains(file) ?? false);

  Future<void> setHidden(Iterable<String> files, bool hide) async {
    final h = await hidden();
    hide ? h.addAll(files) : h.removeAll(files);
    await _saveHidden();
    changes.value++;
  }

  Future<void> _saveHidden() async {
    try {
      await Directory(root).create(recursive: true);
      await File('$root/$_hiddenFile').writeAsString(_hidden!.isEmpty ? '' : '${(_hidden!.toList()..sort()).join('\n')}\n');
    } catch (_) {}
  }

  // --- Deleting. ---

  /// Deletes [photos] with their small pictures (a party's folder goes too once it is empty). Returns the paths deleted.
  Future<List<String>> delete(Iterable<KeptPhoto> photos) async {
    final gone = <String>[];
    final h = await hidden();
    final folders = <String>{};
    for (final p in photos) {
      try {
        await File(p.path).delete();
        gone.add(p.path);
      } catch (_) {}
      try {
        final t = File('$root/$_thumbs/${p.file}');
        if (await t.exists()) await t.delete();
      } catch (_) {}
      h.remove(p.file);
      if (p.file.contains('/')) folders.add(p.file.split('/').first);
    }
    for (final f in folders) {
      for (final d in [Directory('$root/$f'), Directory('$root/$_thumbs/$f')]) {
        try {
          if (await d.exists() && await d.list().isEmpty) await d.delete();
        } catch (_) {}
      }
    }
    await _saveHidden();
    changes.value++;
    return gone;
  }

  /// Takes away the parties [keep] does not keep (never [current], this party's). Returns the paths deleted.
  Future<List<String>> cleanUp(PhotoKeep keep, {String? current, DateTime? now}) async {
    if (keep == PhotoKeep.forever) return const [];
    final all = [for (final p in await parties()) if (p.folder != current) p];
    final old = switch (keep) {
      PhotoKeep.last10 => all.where((p) => p.folder != null).skip(current == null ? 10 : 9).toList(),
      PhotoKeep.months3 => all.where((p) => p.at != null && p.at!.isBefore((now ?? DateTime.now()).subtract(const Duration(days: 91)))).toList(),
      PhotoKeep.forever => const <KeptParty>[],
    };
    if (old.isEmpty) return const [];
    return delete([for (final p in old) ...p.photos]);
  }
}

/// Sharing collages with another app, and showing them in the phone's gallery (Android). Replaced in tests.
class PhotoActions {
  PhotoActions._();

  static const _channel = MethodChannel('remotetunes/photos');

  static Future<bool> Function(List<String> paths) share = (paths) async {
    try {
      return await _channel.invokeMethod<bool>('share', {'paths': paths}) ?? false;
    } catch (_) {
      return false;
    }
  };

  /// Tells the phone's gallery about these files (kept ones appear in it; deleted ones leave it).
  static Future<void> Function(List<String> paths) scan = (paths) async {
    try {
      await _channel.invokeMethod<void>('scan', {'paths': paths});
    } catch (_) {}
  };
}
