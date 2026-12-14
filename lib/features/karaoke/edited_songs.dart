/// Songs of the pack the owner changes: the pack itself cannot be opened, so a song is copied out of it as a plain `.kar` into
/// RemoteTunes/MyKarMid/Edited ("025320 - Patience - Guns N' Roses.kar"). Any editor can change that file; it plays instead of the
/// pack's song of the same number, named by its own title and artist, everywhere (lists, parties, guests, the TV). Deleted, the
/// pack's song is back.
library;

import 'dart:io';
import 'dart:typed_data';

import 'karaoke_intake.dart' show editedFolder;
import 'midi_file.dart';
import 'song_pack.dart';

const _extensions = {'mid', 'kar', 'midi'};

String _name(String path) => path.split(RegExp(r'[\\/]')).last;

/// The pack number a file of the Edited folder stands for: the 6 digits its name starts with.
int? editedNumberOf(String path) {
  final m = RegExp(r'^(\d{6})(?!\d)').firstMatch(_name(path));
  return m == null ? null : int.parse(m.group(1)!);
}

/// The Edited folder inside the owner's folder [myKarMid].
Directory editedDir(String myKarMid) => Directory('$myKarMid${Platform.pathSeparator}$editedFolder');

/// The title and artist written in [bytes] (null: none, or not a song).
({String title, String artist})? _tagsOf(Uint8List bytes) {
  try {
    final f = MidiFile.parse(bytes, fallbackTitle: '');
    return f.title.trim().isEmpty ? null : (title: f.title, artist: f.artist);
  } catch (_) {
    return null;
  }
}

/// Reads the Edited folder [dir] into [pack]: each file whose number is a song of the pack plays instead of it (two for one
/// number: the newest). Returns how many.
Future<int> loadEditedSongs(SongPack pack, Directory dir) async {
  if (!dir.existsSync()) return 0;
  final newest = <int, File>{};
  for (final e in dir.listSync(recursive: true, followLinks: false)) {
    if (e is! File || !_extensions.contains(e.path.split('.').last.toLowerCase())) continue;
    final n = editedNumberOf(e.path);
    if (n == null || pack.byNumber(n) == null) continue;
    final had = newest[n];
    if (had == null || e.lastModifiedSync().isAfter(had.lastModifiedSync())) newest[n] = e;
  }
  for (final e in newest.entries) {
    await useEditedFile(pack, e.key, e.value.path);
  }
  return newest.length;
}

/// [path] plays instead of song [number], named as the file says (after it was changed, too).
Future<void> useEditedFile(SongPack pack, int number, String path) async {
  ({String title, String artist})? tags;
  try {
    tags = _tagsOf(await File(path).readAsBytes());
  } catch (_) {}
  pack.useEdited(number, path, title: tags?.title, artist: tags?.artist);
}

/// Song [number] of [pack] as a plain file in [dir], to be changed: the one there already, else a new copy. Returns its path.
Future<String> copyOutToEdit(SongPack pack, int number, Directory dir) async {
  final had = pack.edited[number];
  if (had != null && File(had).existsSync()) return had;
  final song = pack.byNumber(number);
  if (song == null) throw const SongPackException('That song is not in the pack.');
  final bytes = await pack.bytes(number);
  dir.createSync(recursive: true);
  final label = song.label.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final file = File('${dir.path}${Platform.pathSeparator}${number.toString().padLeft(6, '0')}${label.isEmpty ? '' : ' - $label'}.kar');
  await file.writeAsBytes(bytes, flush: true);
  pack.useEdited(number, file.path);
  return file.path;
}

/// Song [number] is the pack's again: the changed copy is deleted.
Future<void> useThePacksVersion(SongPack pack, int number) async {
  final had = pack.edited[number];
  pack.useOriginal(number);
  if (had != null) {
    try {
      await File(had).delete();
    } on FileSystemException {/* gone already */}
  }
}
