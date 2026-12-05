/// Songs picked from this computer (no cloud): turns the files the browser gave into a catalog the studio can show and play.
/// The details come only from the names (`Artist/Album/01 - Title.mp3`), as the browser gives no tags; that is enough to
/// try the screens offline.
library;

import '../../features/cloud/cloud_models.dart';
import '../../features/cloud/cloud_pickers.dart';

/// The songs for [files], as a catalog. [start] is how many songs the studio already has, so ids stay different when more are added.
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
