/// RemoteTunes/MyKarMid: the owner's own karaoke files. Each time the Karaoke screen opens they are sorted out: a song that is
/// in the song pack already is moved to `rejected`, a new one gets the next free number and a proper name
/// (`000123 - Title - Artist.kar`), and then it is a song of the library like the ones of the pack.
library;

import 'dart:io';

import 'midi_file.dart';
import 'song_pack.dart';

/// Where the owner puts their own `.mid` and `.kar` files, beside Downloads, Music and so on.
const myKarMidFolder = '/storage/emulated/0/RemoteTunes/MyKarMid';

/// Songs already in the pack are moved here (inside the folder above).
const rejectedFolder = 'rejected';

/// The owner's changed copies of songs of the pack (inside the folder above): not sorted, they play instead of the pack's (see
/// edited_songs.dart).
const editedFolder = 'Edited';

const _extensions = {'mid', 'kar', 'midi'};

String _ext(String path) => path.split('.').last.toLowerCase();

String _name(String path) => path.split(RegExp(r'[\\/]')).last;

/// A song's name as a key, the same for "Artist - Title" and "Title - Artist", ignoring case, punctuation, brackets and the
/// words a/an/the.
String songKey(String text) {
  var s = text.toLowerCase().replaceAll('_', ' ');
  s = s.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  s = s.replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ');
  final words = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty && w != 'the' && w != 'a' && w != 'an').toList()..sort();
  return words.join(' ');
}

/// The number at the start of a file name made by this app ("000123 - Title.kar"), or null.
int? customNumberOf(String path) {
  final m = RegExp(r'^(\d{6}) - ').firstMatch(_name(path));
  return m == null ? null : int.parse(m.group(1)!);
}

class IntakeResult {
  const IntakeResult({this.songs = const [], this.added = 0, this.rejected = 0, this.unreadable = 0});

  /// All the numbered songs of the folder, by number.
  final List<String> songs;

  /// Songs numbered and renamed this time.
  final int added;

  /// Songs moved to `rejected` this time (already in the pack, or the same as one added a moment ago).
  final int rejected;

  /// Files that are not MIDI files (moved to `rejected` too).
  final int unreadable;
}

String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// A name that is free in [dir]: [name], or with a number before the dot.
File _freeFile(Directory dir, String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var f = File('${dir.path}${Platform.pathSeparator}$name');
  for (var n = 2; f.existsSync(); n++) {
    f = File('${dir.path}${Platform.pathSeparator}$base ($n)$ext');
  }
  return f;
}

Future<void> _moveToRejected(File file, Directory root) async {
  final dir = Directory('${root.path}${Platform.pathSeparator}$rejectedFolder');
  dir.createSync(recursive: true);
  final target = _freeFile(dir, _name(file.path));
  try {
    await file.rename(target.path);
  } on FileSystemException {
    await file.copy(target.path);
    await file.delete();
  }
}

/// Sorts the files of [root] (the folders inside too, but not `rejected` or `Edited`) as described at the top. [pack] is the song pack in use.
Future<IntakeResult> sortMyKarMid(Directory root, {SongPack? pack}) async {
  if (!root.existsSync()) return const IntakeResult();
  final files = <File>[];
  for (final e in root.listSync(recursive: true, followLinks: false)) {
    if (e is! File || !_extensions.contains(_ext(e.path))) continue;
    final inside = e.path.substring(root.path.length).split(RegExp(r'[\\/]'));
    if (inside.contains(rejectedFolder) || inside.contains(editedFolder)) continue;
    files.add(e);
  }
  files.sort((a, b) => _name(a.path).toLowerCase().compareTo(_name(b.path).toLowerCase()));

  final packMax = pack == null || pack.songs.isEmpty ? 0 : pack.songs.map((s) => s.number).reduce((a, b) => a > b ? a : b);
  final seen = <String>{if (pack != null) for (final s in pack.songs) songKey('${s.title} ${s.artist}')};
  var top = packMax;
  final kept = <(int, String)>[];
  final todo = <File>[];
  for (final f in files) {
    final n = customNumberOf(f.path);
    if (n != null && n > packMax) {
      kept.add((n, f.path));
      if (n > top) top = n;
      seen.add(songKey(_name(f.path).substring(9).replaceFirst(RegExp(r'\.[^.]+$'), '')));
    } else {
      todo.add(f);
    }
  }

  var added = 0;
  var rejected = 0;
  var unreadable = 0;
  for (final f in todo) {
    final stem = _name(f.path).replaceFirst(RegExp(r'\.[^.]+$'), '').replaceFirst(RegExp(r'^\s*\d+\s*-\s*'), '');
    MidiFile? midi;
    try {
      midi = MidiFile.parse(await f.readAsBytes(), fallbackTitle: '');
    } catch (_) {}
    if (midi == null) {
      await _moveToRejected(f, root);
      unreadable++;
      continue;
    }
    final tagged = midi.artist.trim().isNotEmpty && midi.title.trim().isNotEmpty;
    final keys = {songKey(stem), if (tagged) songKey('${midi.title} ${midi.artist}')};
    if (keys.any(seen.contains)) {
      await _moveToRejected(f, root);
      rejected++;
      continue;
    }
    String title;
    String artist;
    if (tagged) {
      title = midi.title.trim();
      artist = midi.artist.trim();
    } else {
      // Files are mostly named "Artist - Title".
      final clean = stem.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final cut = clean.indexOf(' - ');
      if (cut > 0) {
        artist = clean.substring(0, cut).trim();
        title = clean.substring(cut + 3).trim();
      } else {
        title = clean;
        artist = '';
      }
    }
    title = _clean(title);
    artist = _clean(artist);
    if (title.isEmpty) title = 'Song';
    final number = ++top;
    final name = '${number.toString().padLeft(6, '0')} - $title${artist.isEmpty ? '' : ' - $artist'}.${_ext(f.path)}';
    final target = _freeFile(f.parent, name);
    await f.rename(target.path);
    kept.add((number, target.path));
    seen.addAll(keys);
    added++;
  }
  kept.sort((a, b) => a.$1.compareTo(b.$1));
  return IntakeResult(songs: [for (final (_, p) in kept) p], added: added, rejected: rejected, unreadable: unreadable);
}
