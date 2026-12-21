/// The other songs the karaoke list can show beside its karaoke files: the videos of the Tube-oke lists (those the parties
/// add go in its "Party songs" list by themselves) and the music Library's songs, to sing along with the record.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../youtube/youtube_lists.dart';
import '../youtube/youtube_names.dart';

/// What the list shows: every kind, the karaoke files (.mid, .kar and the pack), the Tube-oke videos, or the Library's songs.
enum SongKind {
  all('All'),
  midi('MIDI'),
  video('Videos'),
  mp3('MP3');

  const SongKind(this.label);
  final String label;
}

/// A song from the Library, as the app gives it.
typedef LibrarySong = ({int id, String title, String artist});

/// A video or a Library song, as a row of the karaoke list. Its [key] is what the list holds: 'yt:' and the video's id, or
/// 'mp3:' and the Library's id.
class OtherSong {
  OtherSong(this.key, this.kind, this.title, this.artist) : search = '$title $artist'.toLowerCase();

  final String key;
  final SongKind kind;
  final String title;
  final String artist;

  /// What a search looks in (made once).
  final String search;

  static String videoKey(String id) => 'yt:$id';
  static String musicKey(int id) => 'mp3:$id';
  static String? videoOf(String key) => key.startsWith('yt:') ? key.substring(3) : null;
  static int? musicOf(String key) => key.startsWith('mp3:') ? int.tryParse(key.substring(4)) : null;
  static SongKind kindOf(String key) => key.startsWith('yt:') ? SongKind.video : (key.startsWith('mp3:') ? SongKind.mp3 : SongKind.midi);
}

/// Every video of the Tube-oke lists, each once (in the order of the lists), with the names kept on the phone.
Future<List<OtherSong>> tubeokeVideos({Future<String?> Function() bundled = bundledYtLists, YtNames? names}) async {
  final prefs = await SharedPreferences.getInstance();
  final lists = await loadYtLists(prefs, bundled: bundled);
  final known = names ?? YtNames();
  await known.load();
  final seen = <String>{};
  final all = <OtherSong>[];
  for (final l in lists) {
    for (final id in l.videos) {
      if (!seen.add(id)) continue;
      final name = known[id];
      all.add(OtherSong(OtherSong.videoKey(id), SongKind.video, name?.title ?? 'Video ${all.length + 1}', name?.by ?? l.name));
    }
  }
  return all;
}

/// The Library's songs as rows.
List<OtherSong> librarySongs(List<LibrarySong> songs) => [for (final s in songs) OtherSong(OtherSong.musicKey(s.id), SongKind.mp3, s.title, s.artist)];

/// The karaoke files (already in order, with [nameOf] their sort name) and the other songs in one list by name: both are
/// merged, not sorted again.
/// [mergedByName] in pieces, letting the screen draw between them (60,000 songs take a tenth of a second on a phone).
Future<List<String>> mergedByNameSoftly(List<String> files, String Function(String path) nameOf, List<OtherSong> others, {int piece = 4000}) async {
  if (others.isEmpty) return files;
  final rest = [...others]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  final out = <String>[];
  var j = 0;
  for (var i = 0; i < files.length; i++) {
    if (i > 0 && i % piece == 0) await Future<void>.delayed(Duration.zero);
    final f = files[i];
    final name = nameOf(f).toLowerCase();
    while (j < rest.length && rest[j].title.toLowerCase().compareTo(name) < 0) {
      out.add(rest[j++].key);
    }
    out.add(f);
  }
  for (; j < rest.length; j++) {
    out.add(rest[j].key);
  }
  return out;
}

List<String> mergedByName(List<String> files, String Function(String path) nameOf, List<OtherSong> others) {
  if (others.isEmpty) return files;
  final rest = [...others]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  final out = <String>[];
  var j = 0;
  for (final f in files) {
    final name = nameOf(f).toLowerCase();
    while (j < rest.length && rest[j].title.toLowerCase().compareTo(name) < 0) {
      out.add(rest[j++].key);
    }
    out.add(f);
  }
  for (; j < rest.length; j++) {
    out.add(rest[j].key);
  }
  return out;
}
