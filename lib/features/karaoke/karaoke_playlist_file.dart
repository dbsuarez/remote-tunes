/// Karaoke playlists in a file, to take them to another phone. Each song goes with its name, so the other phone finds it even
/// where it has another path or another number.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'karaoke_playlists.dart';
import 'party_saved.dart';
import 'song_pack.dart';

const karaokePlaylistsFileName = 'remotetunes-karaoke-playlists.json';
const _kind = 'remotetunes-karaoke-playlists';

/// What the other phone needs of a song: where it was, and its name.
typedef SongName = ({String title, String artist});

/// With [guests], the lists of songs guests saved at the parties here: at the other phone they get them back by their name.
Uint8List exportKaraokePlaylists(List<KaraokePlaylist> lists, SongName Function(String path) nameOf, {List<SavedList> guests = const []}) => Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert({
      'kind': _kind,
      'version': 1,
      if (guests.isNotEmpty) 'guests': [for (final g in guests) {'id': g.id, 'name': g.name, 'at': g.at, 'songs': g.songs}],
      'lists': [
        for (final l in lists)
          {
            'name': l.name,
            'songs': [
              for (final path in l.songs)
                () {
                  final n = nameOf(path);
                  return {'path': path, 'title': n.title, 'artist': n.artist};
                }(),
            ],
          },
      ],
    })));

/// The playlists of a file, each song as it was named (null: it is not a file of karaoke playlists).
List<({String name, List<({String path, String title, String artist})> songs})>? readKaraokePlaylists(Uint8List bytes) {
  try {
    final j = jsonDecode(utf8.decode(bytes));
    if (j is! Map || j['kind'] != _kind || j['lists'] is! List) return null;
    String text(Object? v) => v is String ? v.trim() : '';
    return [
      for (final l in j['lists'] as List)
        if (l is Map && text(l['name']).isNotEmpty)
          (
            name: text(l['name']),
            songs: [
              for (final s in (l['songs'] is List ? l['songs'] as List : const []).take(KaraokePlaylists.mostSongs))
                if (s is Map && (text(s['path']).isNotEmpty || text(s['title']).isNotEmpty)) (path: text(s['path']), title: text(s['title']), artist: text(s['artist'])),
            ],
          ),
    ];
  } catch (_) {
    return null;
  }
}

/// The guests' lists of a file (none: it has none, or it is not a file of karaoke playlists).
List<SavedList> readGuestLists(Uint8List bytes) {
  try {
    final j = jsonDecode(utf8.decode(bytes));
    if (j is! Map || j['kind'] != _kind || j['guests'] is! List) return const [];
    return [
      for (final g in j['guests'] as List)
        if (g is Map && g['id'] is String && g['name'] is String && g['at'] is int)
          (id: g['id'] as String, name: g['name'] as String, at: g['at'] as int, songs: PartySaved.clean(g['songs'])),
    ];
  } catch (_) {
    return const [];
  }
}

String _plain(String s) => s.toLowerCase().replaceAll(RegExp(r"['’]"), '').replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

/// Finds songs of another phone among the songs here: the same pack number with the same title, the same file, or a song of
/// the same title (and artist, when both have one).
class SongFinder {
  SongFinder({required this.pack, required this.files, required this.nameOf, required this.exists});

  final SongPack? pack;

  /// The song files here (not those of the pack).
  final List<String> files;
  final SongName Function(String path) nameOf;
  final bool Function(String path) exists;

  late final Map<String, List<String>> _byTitle = () {
    final m = <String, List<String>>{};
    for (final s in pack?.songs ?? const <PackSong>[]) {
      (m[_plain(s.title)] ??= []).add(s.path);
    }
    for (final f in files) {
      (m[_plain(nameOf(f).title)] ??= []).add(f);
    }
    return m;
  }();

  late final Map<String, String> _byFileName = {for (final f in files) _fileName(f): f};

  static String _fileName(String path) => path.split(RegExp(r'[\\/]')).last.toLowerCase();

  /// The path of that song here (null: it is not on this phone).
  String? find(({String path, String title, String artist}) s) {
    final title = _plain(s.title);
    if (isPackPath(s.path)) {
      final here = pack?.byPath(s.path);
      if (here != null && (title.isEmpty || _plain(here.title) == title)) return here.path;
    } else if (s.path.isNotEmpty) {
      if (files.contains(s.path) || exists(s.path)) return s.path;
      if (_byFileName[_fileName(s.path)] case final f?) return f;
    }
    if (title.isEmpty) return null;
    final same = _byTitle[title] ?? const [];
    if (same.isEmpty) return null;
    final artist = _plain(s.artist);
    if (artist.isEmpty) return same.first;
    for (final p in same) {
      final a = _plain(nameOf(p).artist);
      if (a == artist || a.isEmpty) return p;
    }
    return null;
  }
}

/// Adds the playlists of a file: a playlist that is here already with the same songs is left out, one of the same name
/// with other songs comes in with a number after its name.
Future<({int lists, int songs, int missing})> importKaraokePlaylists(
  KaraokePlaylists into,
  List<({String name, List<({String path, String title, String artist})> songs})> read,
  SongFinder finder,
) async {
  var lists = 0, songs = 0, missing = 0;
  for (final l in read) {
    final paths = <String>[];
    for (final s in l.songs) {
      final p = finder.find(s);
      if (p == null) {
        missing++;
      } else {
        paths.add(p);
      }
    }
    if (paths.isEmpty) continue;
    final key = paths.toSet();
    if (into.lists.any((x) => x.name.toLowerCase() == l.name.toLowerCase() && x.songs.toSet().containsAll(key) && key.containsAll(x.songs))) continue;
    final taken = {for (final x in into.lists) x.name.toLowerCase()};
    var name = l.name;
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = '${l.name} $n';
    }
    final made = await into.create(name, paths);
    if (made == null) break;
    lists++;
    songs += made.songs.length;
  }
  return (lists: lists, songs: songs, missing: missing);
}
