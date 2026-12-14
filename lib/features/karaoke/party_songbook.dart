/// The songs of the pack as a book a guest can leaf through: sorted by title or by artist, a letter at a time, a page at a time.
/// (The whole list is never sent: a pack has tens of thousands of songs.)
library;

import 'party_server.dart' show PartySong;

typedef SongbookPage = ({List<PartySong> songs, int total, int pages, List<String> letters});

class PartySongbook {
  PartySongbook(this.source, {this.pageSize = 40});

  final List<PartySong> Function() source;
  final int pageSize;

  List<PartySong>? _from;
  int _length = -1;
  final _sorted = <String, List<PartySong>>{};
  final _letters = <String, List<String>>{};

  /// The letter a song is filed under: the first letter or digit of what it is sorted by, and # for anything else.
  static String letterOf(String text) {
    for (final r in text.runes) {
      final c = String.fromCharCode(r).toUpperCase();
      if (RegExp(r'[A-Z]').hasMatch(c)) return c;
      if (RegExp(r'[0-9]').hasMatch(c)) return '#';
      if (c.trim().isNotEmpty && !'"\'([¿¡-.'.contains(c)) return '#';
    }
    return '#';
  }

  List<PartySong> _list(String by) {
    final all = source();
    if (_from == null || _length != all.length || !identical(_from, all)) {
      _sorted.clear();
      _letters.clear();
      _from = all;
      _length = all.length;
    }
    return _sorted.putIfAbsent(by, () {
      // The names are lowered once per song, not at every comparison (60,000 songs on a TV).
      final keyed = [
        for (final s in all) (by == 'artist' ? s.artist.toLowerCase() : s.title.toLowerCase(), by == 'artist' ? s.title.toLowerCase() : s.artist.toLowerCase(), s),
      ]..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0 ? c : a.$2.compareTo(b.$2);
        });
      return [for (final k in keyed) k.$3];
    });
  }

  /// Page [page] (from 0) of the songs filed under [letter] (all of them when empty), by title or by artist.
  SongbookPage browse({String by = 'title', String letter = '', int page = 0}) {
    final b = by == 'artist' ? 'artist' : 'title';
    final sorted = _list(b);
    String of(PartySong s) => letterOf(b == 'artist' ? s.artist : s.title);
    final letters = _letters.putIfAbsent(b, () => ({for (final s in sorted) of(s)}.toList()..sort((a, c) => a == '#' ? 1 : (c == '#' ? -1 : a.compareTo(c)))));
    final chosen = letter.isEmpty ? sorted : [for (final s in sorted) if (of(s) == letter.toUpperCase()) s];
    final pages = chosen.isEmpty ? 1 : (chosen.length / pageSize).ceil();
    final p = page.clamp(0, pages - 1);
    return (songs: chosen.skip(p * pageSize).take(pageSize).toList(), total: chosen.length, pages: pages, letters: letters);
  }
}
