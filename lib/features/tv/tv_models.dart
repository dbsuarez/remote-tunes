/// What the phone tells the TV to show besides the song: its colours (the skin), the queue, the rows of the home screen and the
/// search results, and a Tube-oke list to play. Plain data; the messages are in `tv_protocol.dart`.
library;

import 'dart:ui' show Color;

import '../../core/theme/skin.dart';

/// The skin as it is sent: colours as numbers.
Map<String, Object?> skinToTv(Skin s) => {
      'id': s.id,
      'name': s.name,
      'bg': s.background.toARGB32(),
      'surface': s.surface.toARGB32(),
      'surfaceHigh': s.surfaceHigh.toARGB32(),
      'outline': s.outline.toARGB32(),
      'primary': s.primary.toARGB32(),
      'secondary': s.secondary.toARGB32(),
      'radius': s.cardRadius,
    };

/// The skin in a message, or null when it is not one.
Skin? skinFromTv(Object? m) {
  if (m is! Map) return null;
  int? n(String k) => m[k] is num ? (m[k] as num).toInt() : null;
  final bg = n('bg'), surface = n('surface'), high = n('surfaceHigh'), outline = n('outline'), primary = n('primary'), secondary = n('secondary');
  if (bg == null || surface == null || high == null || outline == null || primary == null || secondary == null) return null;
  return Skin(
    id: (m['id'] as String?) ?? 'tv',
    name: (m['name'] as String?) ?? 'TV',
    background: Color(bg),
    surface: Color(surface),
    surfaceHigh: Color(high),
    outline: Color(outline),
    primary: Color(primary),
    secondary: Color(secondary),
    cardRadius: (m['radius'] as num?)?.toDouble() ?? 16,
  );
}

/// A song waiting in the queue of the phone.
class TvQueueItem {
  const TvQueueItem({required this.id, required this.title, required this.artist, this.artUrl});

  /// What the phone knows it by (asked back when it is chosen).
  final int id;
  final String title;
  final String artist;
  final String? artUrl;
}

/// One card on the home screen or in the search results: a song, a playlist of the phone or a Tube-oke list.
class TvCard {
  const TvCard({required this.kind, required this.id, required this.title, this.sub = '', this.artUrl});

  /// `song`, `playlist` or `yt`.
  final String kind;
  final String id;
  final String title;
  final String sub;
  final String? artUrl;
}

/// A list of the library the TV is browsing, filled page by page: [cards] are what has come, [total] how many there are.
class TvList {
  TvList({this.total = 0});

  int total;
  final List<TvCard> cards = [];

  /// A page has been asked for and has not come yet.
  bool loading = true;

  bool get complete => cards.length >= total && !loading;
}

/// A line of cards under a heading.
class TvRow {
  const TvRow({required this.title, required this.cards});

  final String title;
  final List<TvCard> cards;
}

/// A Tube-oke list the TV plays itself: the video ids (the TV runs the YouTube player).
class TvYt {
  const TvYt({required this.name, required this.ids, this.start = 0, this.paused = false, this.at = 0, this.party = false, this.volume = 1});

  /// The share of its sound it plays at (a party's quiet hours).
  final double volume;

  /// Seconds into the first video, and whether it is a song of a party (the phone is told how it goes).
  final int at;
  final bool party;

  final String name;
  final List<String> ids;
  final int start;
  final bool paused;
}
