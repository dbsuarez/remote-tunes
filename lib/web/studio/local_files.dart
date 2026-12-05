/// Songs picked from this computer (no cloud): turns the files the browser gave into a catalog the studio can show and play.
/// The names give a first guess (`Artist/Album/01 - Title.mp3`); the tags of the file (title, artist, album, track, year, genre,
/// cover, length) replace it where the file has them; and what the owner changed in the studio (kept in the browser) comes last.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../features/cloud/cloud_models.dart';
import '../../features/cloud/cloud_pickers.dart';
import 'local_access.dart';
import 'tag_reader.dart';

/// The songs for [files], from their names only (no tags read). [start] is how many songs the studio already has, so ids stay different.
CloudCatalog localCatalog(List<LocalSongFile> files, {int start = 0}) {
  final songs = <CloudSong>[];
  for (final f in files) {
    songs.add(_song(f, 'local-${start + songs.length}'));
  }
  return CloudCatalog(songs);
}

CloudSong _song(LocalSongFile f, String id) {
  final dot = f.name.lastIndexOf('.');
  var base = dot > 0 ? f.name.substring(0, dot) : f.name;
  // A track number in front: "01 - ", "01. ", "01 ".
  int? track;
  final m = RegExp(r'^(\d{1,3})\s*[-._)]?\s+(?=\S)').firstMatch(base);
  if (m != null) {
    track = int.tryParse(m.group(1)!);
    base = base.substring(m.end);
  }
  final folders = f.folder.split('/').where((e) => e.isNotEmpty).toList();
  var artist = folders.length >= 2 ? folders[folders.length - 2] : '';
  final album = folders.isNotEmpty ? folders.last : '';
  var title = base.trim();
  // "Artist - Title" in the name, when the folders did not say who it is.
  final dash = title.indexOf(' - ');
  if (dash > 0 && artist.isEmpty) {
    artist = title.substring(0, dash).trim();
    title = title.substring(dash + 3).trim();
  }
  if (title.isEmpty) title = f.name;
  return CloudSong(id: id, title: title, artist: artist, album: album, track: track, audioKey: f.url, sizeBytes: f.size);
}

/// Pictures turned into addresses once each: songs of an album share one picture, so one address.
class CoverCache {
  CoverCache(this.make);

  final String Function(Uint8List bytes, String mime) make;
  final _urls = <String, String>{};
  final _made = <String, (Uint8List, String)>{};

  /// The picture behind an address this cache made (to send it up to the cloud); null if it is not one of its own.
  (Uint8List, String)? picture(String url) => _made[url];

  String urlFor(Uint8List bytes, String mime) {
    // The size and a few bytes along the picture tell two pictures apart well enough.
    var h = bytes.length;
    for (var i = 0; i < bytes.length; i += (bytes.length ~/ 64) + 1) {
      h = (h * 31 + bytes[i]) & 0x3FFFFFFF;
    }
    return _urls.putIfAbsent('$h/${bytes.length}/$mime', () {
      final url = make(bytes, mime);
      _made[url] = (bytes, mime);
      return url;
    });
  }
}

/// What the owner changed in a song: the words (null = as the file has it). Kept in the browser; the file itself is never touched.
class LocalEdit {
  const LocalEdit({this.title, this.artist, this.album, this.genre, this.year, this.track});

  final String? title, artist, album, genre;
  final int? year, track;

  Map<String, Object?> toJson() => {'title': title, 'artist': artist, 'album': album, 'genre': genre, 'year': year, 'track': track}..removeWhere((_, v) => v == null);

  static LocalEdit? fromJson(Object? j) {
    if (j is! Map) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    int? n(String k) => j[k] is int ? j[k] as int : null;
    return LocalEdit(title: s('title'), artist: s('artist'), album: s('album'), genre: s('genre'), year: n('year'), track: n('track'));
  }

  CloudSong applyTo(CloudSong s) => s.copyWith(title: title, artist: artist, album: album, genre: genre, year: year, track: track);

  /// The details of [s] as an edit.
  static LocalEdit of(CloudSong s) => LocalEdit(title: s.title, artist: s.artist, album: s.album, genre: s.genre, year: s.year, track: s.track);
}

const _editPrefix = 'edit/';
const _coverPrefix = 'cover/';

/// Keeps the new details of the song [fileKey].
Future<void> saveLocalEdit(LocalStore store, String fileKey, CloudSong s) => store.put('$_editPrefix$fileKey', jsonEncode(LocalEdit.of(s).toJson()));

/// Keeps a cover the owner chose for the song [fileKey].
Future<void> saveLocalCover(LocalStore store, String fileKey, Uint8List bytes, String mime) => store.put('$_coverPrefix$fileKey', jsonEncode({'m': mime, 'b': base64Encode(bytes)}));

/// A mime type for a picture from its first bytes.
String pictureMime(Uint8List b) => b.length > 3 && b[0] == 0x89 && b[1] == 0x50 ? 'image/png' : 'image/jpeg';

/// What a read of a folder's songs gives: the catalog, and which file each song (by id) came from.
class LocalLibrary {
  const LocalLibrary(this.catalog, this.files);

  final CloudCatalog catalog;
  final Map<String, LocalSongFile> files;
}

/// Reads the songs of [files]: tags and covers from the files (a few at a time), the owner's changes over them.
/// [start] is how many songs the studio already has. [progress] is told how many are done.
Future<LocalLibrary> readLocalLibrary(
  List<LocalSongFile> files, {
  required LocalStore store,
  required CoverCache covers,
  int start = 0,
  void Function(int done, int total)? progress,
  int parallel = 6,
}) async {
  final sorted = [...files]..sort((a, b) {
      final c = a.folder.toLowerCase().compareTo(b.folder.toLowerCase());
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  final edited = (await store.keys(_editPrefix)).toSet();
  final covered = (await store.keys(_coverPrefix)).toSet();
  final songs = List<CloudSong?>.filled(sorted.length, null);
  var done = 0;

  Future<void> one(int i) async {
    final f = sorted[i];
    var song = _song(f, 'local-${start + i}');
    final dot = f.name.lastIndexOf('.');
    final ext = dot > 0 ? f.name.substring(dot + 1) : '';
    final read = f.read;
    if (read != null) {
      final t = await readLocalTags(read, f.size, ext);
      String pick(String tag, String guess) => tag.isNotEmpty ? tag : guess;
      final cover = t.cover;
      song = CloudSong(
        id: song.id,
        title: pick(t.title, song.title),
        artist: pick(t.artist, song.artist),
        album: pick(t.album, song.album),
        genre: t.genre,
        year: t.year,
        track: t.track ?? song.track,
        durationSeconds: t.durationSeconds,
        audioKey: song.audioKey,
        artKey: cover == null || cover.isEmpty ? null : covers.urlFor(cover, t.coverMime.isEmpty ? pictureMime(cover) : t.coverMime),
        sizeBytes: song.sizeBytes,
      );
    }
    final k = f.key;
    if (edited.contains('$_editPrefix$k')) {
      final raw = await store.get('$_editPrefix$k');
      if (raw is String) {
        try {
          final e = LocalEdit.fromJson(jsonDecode(raw));
          if (e != null) song = e.applyTo(song);
        } catch (_) {}
      }
    }
    if (covered.contains('$_coverPrefix$k')) {
      final raw = await store.get('$_coverPrefix$k');
      if (raw is String) {
        try {
          final j = jsonDecode(raw);
          if (j is Map && j['b'] is String) {
            final bytes = base64Decode(j['b'] as String);
            song = song.copyWith(artKey: covers.urlFor(bytes, j['m'] is String ? j['m'] as String : pictureMime(bytes)));
          }
        } catch (_) {}
      }
    }
    songs[i] = song;
    progress?.call(++done, sorted.length);
  }

  var next = 0;
  Future<void> worker() async {
    while (next < sorted.length) {
      final i = next++;
      await one(i);
    }
  }

  await Future.wait([for (var w = 0; w < parallel; w++) worker()]);
  return LocalLibrary(
    CloudCatalog([for (final s in songs) s!]),
    {for (var i = 0; i < sorted.length; i++) 'local-${start + i}': sorted[i]},
  );
}
