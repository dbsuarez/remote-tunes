/// The orders song lists, the queue and the folder list can be put in. Shared by both phones.
library;

import 'protocol/library_models.dart';

/// A song list's order. [usual] is the list's own (track order, play order, playlist order...).
enum SongSort { usual, title, artist, album, newest, oldest, longest, recent }

extension SongSortX on SongSort {
  String get label => switch (this) {
        SongSort.usual => 'Usual order',
        SongSort.title => 'Title',
        SongSort.artist => 'Artist',
        SongSort.album => 'Album',
        SongSort.newest => 'Newest added',
        SongSort.oldest => 'Oldest added',
        SongSort.longest => 'Longest',
        SongSort.recent => 'Recently played',
      };

  static SongSort parse(String? name) => SongSort.values.where((s) => s.name == name).firstOrNull ?? SongSort.usual;
}

/// What the queue can be sorted by (it knows no dates).
const queueSorts = [SongSort.title, SongSort.artist, SongSort.album, SongSort.longest];

/// The order of two songs under one of the [queueSorts].
int compareSongs(SongSort sort, RemoteSong a, RemoteSong b) {
  int text(String x, String y) => x.toLowerCase().compareTo(y.toLowerCase());
  // Nothing to go by goes last.
  int named(String x, String y) => x.isEmpty == y.isEmpty ? text(x, y) : (x.isEmpty ? 1 : -1);
  int track() => (a.trackNumber ?? 9999).compareTo(b.trackNumber ?? 9999);
  int first(List<int Function()> steps) {
    for (final step in steps) {
      final d = step();
      if (d != 0) return d;
    }
    return 0;
  }

  return switch (sort) {
    SongSort.artist => first([() => named(a.artist, b.artist), () => text(a.album, b.album), track, () => text(a.title, b.title)]),
    SongSort.album => first([() => named(a.album, b.album), track, () => text(a.title, b.title)]),
    SongSort.longest => first([() => b.durationSeconds.compareTo(a.durationSeconds), () => text(a.title, b.title)]),
    _ => text(a.title, b.title),
  };
}

/// The folder list's order.
enum FolderSort { name, nameBack, songs }

extension FolderSortX on FolderSort {
  String get label => switch (this) {
        FolderSort.name => 'Name',
        FolderSort.nameBack => 'Name, Z to A',
        FolderSort.songs => 'Most songs',
      };

  static FolderSort parse(String? name) => FolderSort.values.where((s) => s.name == name).firstOrNull ?? FolderSort.name;
}
