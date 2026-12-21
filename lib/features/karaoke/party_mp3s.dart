/// The MP3s guests can put on at a party (the guest page's MP3s tab): the files in RemoteTunes/MP3s (folders inside too) on any
/// device, and on a phone or tablet the songs of the player's library as well. They play in their turn with the karaoke
/// background and their timed words, and none of the karaoke things (no score, no timer, no melody).
///
/// In the queue a file is its own path; a library song is `mp3:` and its number in the library (as the Karaoke list has it).
library;

import 'dart:io';

import '../tv/tv_copy.dart' show remoteTunesRoot;
import 'party_server.dart' show PartySong;
import 'song_kinds.dart' show LibrarySong, OtherSong;

/// The folder of the MP3s, as it is in the MEGA folder too (the `MP3s` kind of the extras).
const partyMp3Kind = 'MP3s';
const partyMp3Folder = '$remoteTunesRoot/$partyMp3Kind';

/// The sound files that count as MP3s.
const partyMp3Extensions = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav'};

String _extOf(String path) {
  final tail = path.split(RegExp(r'[\\/]')).last;
  final dot = tail.lastIndexOf('.');
  return dot < 0 ? '' : tail.substring(dot + 1).toLowerCase();
}

/// An MP3 of the party (a file of one, or a song of the library), not a karaoke song.
bool isPartyMp3(String path) => path.startsWith('mp3:') || partyMp3Extensions.contains(_extOf(path));

/// The library's number of the song at [path] (null: a file).
int? partyMp3LibraryId(String path) => OtherSong.musicOf(path);

/// The title and the artist of a file by its name: "Artist - Title.mp3" (only the title when there is no " - ").
({String title, String artist}) partyMp3NameOf(String path) {
  final tail = path.split(RegExp(r'[\\/]')).last;
  final dot = tail.lastIndexOf('.');
  final name = (dot > 0 ? tail.substring(0, dot) : tail).replaceAll('_', ' ').trim();
  final dash = name.indexOf(' - ');
  if (dash <= 0) return (title: name, artist: '');
  return (title: name.substring(dash + 3).trim(), artist: name.substring(0, dash).trim());
}

/// The sound files under [folder] and the folders in it, sorted by their path (none when it is not there).
List<PartySong> partyMp3FilesIn(String folder) {
  final found = <PartySong>[];
  try {
    final dir = Directory(folder);
    if (!dir.existsSync()) return found;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File || e.path.endsWith('.part') || !partyMp3Extensions.contains(_extOf(e.path))) continue;
      final n = partyMp3NameOf(e.path);
      found.add(PartySong(number: 0, title: n.title, artist: n.artist, path: e.path));
    }
  } catch (_) {}
  found.sort((a, b) => a.path.compareTo(b.path));
  return found;
}

/// The party's MP3s: found by their path, and searched by the words of their title and artist.
class PartyMp3s {
  PartyMp3s(List<PartySong> songs) : songs = List.unmodifiable(songs) {
    for (final s in this.songs) {
      _byPath[s.path] = s;
    }
  }

  /// None: the MP3s tab is not shown.
  static final none = PartyMp3s(const []);

  /// The files of [folder], then the [library]'s songs that are not the same song again (by artist and title).
  factory PartyMp3s.of({String folder = partyMp3Folder, List<LibrarySong> library = const []}) {
    final files = partyMp3FilesIn(folder);
    String same(String title, String artist) => '${artist.trim().toLowerCase()}|${title.trim().toLowerCase()}';
    final seen = {for (final f in files) same(f.title, f.artist)};
    return PartyMp3s([
      ...files,
      for (final s in library)
        if (seen.add(same(s.title, s.artist))) PartySong(number: 0, title: s.title, artist: s.artist, path: OtherSong.musicKey(s.id)),
    ]);
  }

  final List<PartySong> songs;
  final _byPath = <String, PartySong>{};

  bool get isEmpty => songs.isEmpty;

  PartySong? known(String path) => _byPath[path];

  /// The songs with every word of [words] in their title or artist, by title (at most [limit]); none for no words.
  List<PartySong> search(String words, int limit) {
    final w = words.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return const [];
    final found = [for (final s in songs) if (w.every('${s.title} ${s.artist}'.toLowerCase().contains)) s]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return found.take(limit).toList();
  }
}
