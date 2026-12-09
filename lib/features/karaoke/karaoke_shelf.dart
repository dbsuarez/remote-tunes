/// The karaoke songs the app knows about, for anything outside the Karaoke screen (the TV asks for them): the song pack's songs and
/// the owner's own numbered files of MyKarMid. The Karaoke screen fills [custom] each time it looks for songs.
library;

import 'party_server.dart' show PartySong;
import 'song_pack.dart';

class KaraokeShelf {
  KaraokeShelf._();

  /// The owner's own songs by number.
  static List<PartySong> custom = const [];

  static List<PartySong> songs() {
    final pack = SongPack.current;
    return [
      if (pack != null) for (final s in pack.songs) PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path),
      ...custom,
    ];
  }
}
