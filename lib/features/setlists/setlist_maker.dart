/// Setlists: ordered lists of songs made by the app from what it knows of them (how lively they are, how often they were
/// played or skipped, when last, the favourites), for a karaoke night or for listening. Plain code: no network, nothing kept
/// here (see setlist_store.dart), fast with thousands of songs.
library;

import 'dart:math';

/// The kinds of setlist.
enum SetlistKind {
  // The karaoke ones (in Karaoke's menu), made from the karaoke songs and what the parties sang.
  karaokeNight('Karaoke Night', 'Lively openers, the crowd favourites in the middle, a big finish.', karaoke: true),
  karaokeWarmUp('Warm Up', 'Songs sung at your parties before (or in your karaoke playlists), from easy to lively.', karaoke: true),
  slowSongs('Slow Songs', 'Ballads and love songs (a slow tempo), for a quiet hour.', karaoke: true),
  notSungYet('Not Sung Yet', 'Songs no party has sung, or not for a long while.', karaoke: true),
  duets('Duets', 'Songs for two: two singers in the artist, "Duet" in the title, or the parts marked in the words. Hold a song to take it out.', karaoke: true),
  birit('Birit', 'The big songs: a high, wide melody with long high notes, from moderate to the hardest. Hold a song to take it out.', karaoke: true),
  // The music ones (in Playlists), made from the music library.
  warmUp('Warm Up', 'Songs you know, from easy to lively.'),
  chill('Chill Session', 'Slow and soft songs, for the background.'),
  newToYou('New to You', 'Songs you have never played, or not for a long while.');

  const SetlistKind(this.label, this.help, {this.karaoke = false});
  final String label;
  final String help;

  /// Made from the karaoke songs (else from the music library).
  final bool karaoke;

  /// The music kind whose rules it follows (a karaoke Warm Up is made like the music one).
  SetlistKind get rule => switch (this) {
        karaokeWarmUp => warmUp,
        slowSongs => chill,
        notSungYet => newToYou,
        _ => this,
      };

  /// The kinds of the karaoke part, or of the music.
  static List<SetlistKind> of({required bool karaoke}) => [for (final k in values) if (k.karaoke == karaoke) k];
}

/// How lively a song is.
enum Energy { slow, mid, lively }

/// A song as the setlists see it. [key] is what the list keeps: a song's id in the library, or a karaoke song's path.
class SetlistSong {
  const SetlistSong({
    required this.key,
    required this.title,
    this.artist = '',
    this.seconds,
    this.energy = Energy.mid,
    this.plays = 0,
    this.skips = 0,
    this.lastPlayed,
    this.favorite = false,
    this.duet = false,
    this.birit = false,
    this.power,
  });

  final Object key;

  /// For two singers (Duets), one of the big songs (Birit), and how hard it is to sing (null: not known).
  final bool duet;
  final bool birit;
  final double? power;
  final String title;
  final String artist;

  /// How long it lasts (null: not known).
  final int? seconds;
  final Energy energy;
  final int plays;
  final int skips;
  final DateTime? lastPlayed;
  final bool favorite;

  /// The same song, put in Duets or Birit or taken out (the owner's say).
  SetlistSong marked({bool? duet, bool? birit}) => SetlistSong(
        key: key, title: title, artist: artist, seconds: seconds, energy: energy, plays: plays, skips: skips, lastPlayed: lastPlayed,
        favorite: favorite, duet: duet ?? this.duet, birit: birit ?? this.birit, power: power);

  /// The length counted for a song whose own is not known.
  static const usualSeconds = 4 * 60;

  int get length => seconds == null || seconds! <= 0 ? usualSeconds : seconds!;

  /// Played often and seldom skipped: the songs everyone knows.
  double get liked => plays + (favorite ? 5 : 0) - skips * 1.5;
}

/// How lively a song is, from its genre and title (the library has no tempo). Unknown: in the middle.
Energy energyOf({String? genre, String title = ''}) {
  final g = (genre ?? '').toLowerCase();
  final t = title.toLowerCase();
  const slowWords = ['ballad', 'acoustic', 'unplugged', 'ambient', 'classical', 'lounge', 'chill', 'lo-fi', 'lofi', 'new age', 'easy listening', 'piano', 'lullaby', 'meditation', 'soundtrack', 'instrumental', 'bossa', 'slow'];
  const livelyWords = ['rock', 'metal', 'punk', 'dance', 'edm', 'electro', 'house', 'techno', 'trance', 'disco', 'hip hop', 'hip-hop', 'rap', 'reggaeton', 'ska', 'funk', 'party', 'drum', 'dubstep', 'k-pop', 'kpop', 'eurobeat', 'budots'];
  bool any(String s, List<String> words) => words.any(s.contains);
  if (any(t, const ['acoustic', 'unplugged', 'ballad', 'lullaby'])) return Energy.slow;
  if (any(t, const ['remix', 'club mix', 'dance mix'])) return Energy.lively;
  if (g.contains('soft rock') || g.contains('slow rock')) return Energy.slow;
  if (any(g, slowWords)) return Energy.slow;
  if (any(g, livelyWords)) return Energy.lively;
  return Energy.mid;
}

/// How lively a karaoke song is, from its tempo in beats a minute.
Energy energyOfTempo(double? bpm) {
  if (bpm == null || bpm <= 0) return Energy.mid;
  if (bpm >= 118) return Energy.lively;
  if (bpm <= 86) return Energy.slow;
  return Energy.mid;
}

/// The songs of a [kind] of setlist from [all], about [minutes] long, in their order. Another [random] gives another list
/// made by the same rules.
List<SetlistSong> makeSetlist(SetlistKind kind, List<SetlistSong> all, {required Random random, DateTime? now, int minutes = 50}) {
  final at = now ?? DateTime.now();
  final pool = _poolFor(kind.rule, all, at);
  if (pool.isEmpty) return const [];
  // Each song's chance, with some luck mixed in so each list differs.
  final scored = [for (final s in pool) (song: s, score: _weight(kind.rule, s, at) * (0.55 + random.nextDouble() * 0.9))]..sort((a, b) => b.score.compareTo(a.score));
  final picked = <SetlistSong>[];
  var seconds = 0, slow = 0;
  final target = minutes * 60;
  for (final p in scored) {
    if (seconds >= target) break;
    // The same artist only so often in one list.
    if (p.song.artist.isNotEmpty && picked.where((s) => _sameArtist(s, p.song)).length >= 3) continue;
    // Slow songs a third of the list at most (but in a Chill Session), so they can be spread out.
    if (kind.rule != SetlistKind.chill && kind != SetlistKind.duets && kind != SetlistKind.birit && p.song.energy == Energy.slow && slow >= picked.length ~/ 3 + 1) continue;
    if (p.song.energy == Energy.slow) slow++;
    picked.add(p.song);
    seconds += p.song.length;
  }
  final ordered = switch (kind.rule) {
    SetlistKind.karaokeNight => _energyCurve(picked),
    SetlistKind.warmUp => _rising(picked, random),
    SetlistKind.chill => [...picked]..shuffle(random),
    SetlistKind.newToYou => [...picked]..shuffle(random),
    SetlistKind.duets => [...picked]..shuffle(random),
    // From moderate to the hardest: the night builds up.
    SetlistKind.birit => [...picked]..sort((a, b) => (a.power ?? 0).compareTo(b.power ?? 0)),
    _ => picked,
  };
  // Karaoke Night's 2 openers and its finale stay where they are.
  final fixed = kind == SetlistKind.karaokeNight && ordered.length >= 4;
  final spread = spreadArtists(ordered, from: fixed ? 2 : 1, end: fixed ? ordered.length - 1 : null);
  // Birit keeps its rising order (the same singer is still kept apart); its slow songs may follow each other.
  if (kind == SetlistKind.birit) return spread;
  return kind.rule == SetlistKind.chill ? spread : limitSlowRuns(spread, end: fixed ? spread.length - 1 : null);
}

/// The total length of [songs], in seconds (a song of unknown length counts as [SetlistSong.usualSeconds]).
int lengthOf(Iterable<SetlistSong> songs) => songs.fold(0, (n, s) => n + s.length);

List<SetlistSong> _poolFor(SetlistKind kind, List<SetlistSong> all, DateTime at) {
  final longAgo = at.subtract(const Duration(days: 60));
  bool tooSkipped(SetlistSong s) => s.skips >= 3 && s.skips > s.plays;
  return switch (kind) {
    SetlistKind.karaokeNight => [for (final s in all) if (!tooSkipped(s)) s],
    SetlistKind.warmUp => [for (final s in all) if ((s.plays > 0 || s.favorite) && !tooSkipped(s) && s.energy != Energy.slow) s],
    SetlistKind.chill => [for (final s in all) if (s.energy != Energy.lively && !tooSkipped(s)) s],
    SetlistKind.newToYou => [for (final s in all) if ((s.plays == 0 || (s.lastPlayed != null && s.lastPlayed!.isBefore(longAgo))) && !tooSkipped(s)) s],
    SetlistKind.duets => [for (final s in all) if (s.duet) s],
    SetlistKind.birit => [for (final s in all) if (s.birit) s],
    _ => const [],
  };
}

double _weight(SetlistKind kind, SetlistSong s, DateTime at) {
  final liked = max(0.0, s.liked);
  final days = s.lastPlayed == null ? 365 : at.difference(s.lastPlayed!).inDays.clamp(0, 365);
  return switch (kind) {
    // Crowd favourites first, and some of the rest so it is not the same night again.
    SetlistKind.karaokeNight => 1 + sqrt(liked) * 2 + (s.energy == Energy.lively ? 1 : 0),
    // Known songs, not the ones heard yesterday.
    SetlistKind.warmUp => 1 + sqrt(liked) + min(days, 30) / 15,
    SetlistKind.chill => (s.energy == Energy.slow ? 3 : 1) + sqrt(liked) / 2,
    // The favourites gone quiet first.
    SetlistKind.newToYou => 1 + (s.favorite ? 3 : 0) + days / 120,
    SetlistKind.duets || SetlistKind.birit => 1 + sqrt(liked),
    _ => 1,
  };
}

/// Karaoke Night: 2 lively openers (the best known), the crowd favourites in the middle, the energy going up and down, and the
/// liveliest best-known song last.
List<SetlistSong> _energyCurve(List<SetlistSong> songs) {
  if (songs.length < 4) return [...songs]..sort((a, b) => b.energy.index.compareTo(a.energy.index));
  int byLiked(SetlistSong a, SetlistSong b) => b.liked.compareTo(a.liked);
  final lively = songs.where((s) => s.energy == Energy.lively).toList()..sort(byLiked);
  final mid = songs.where((s) => s.energy == Energy.mid).toList()..sort(byLiked);
  final slow = songs.where((s) => s.energy == Energy.slow).toList()..sort(byLiked);
  SetlistSong? take(List<SetlistSong> from) => from.isEmpty ? null : from.removeAt(0);
  // The finale: the best-known lively song (else the best-known of what is left).
  final finale = take(lively) ?? take(mid) ?? take(slow)!;
  final opening = [for (var i = 0; i < 2; i++) take(lively) ?? take(mid) ?? take(slow)].whereType<SetlistSong>().toList();
  // The middle takes turns: lively, mid, lively, slow...; the best known of each come first, so they meet in the middle.
  final middle = <SetlistSong>[];
  const turns = [Energy.lively, Energy.mid, Energy.lively, Energy.slow, Energy.mid];
  var i = 0;
  while (lively.isNotEmpty || mid.isNotEmpty || slow.isNotEmpty) {
    final want = turns[i++ % turns.length];
    final from = switch (want) { Energy.lively => lively, Energy.mid => mid, Energy.slow => slow };
    final s = take(from) ?? take(mid) ?? take(lively) ?? take(slow);
    if (s != null) middle.add(s);
  }
  // The best known songs to the middle of the night.
  final known = [...middle]..sort(byLiked);
  final top = known.take(max(1, middle.length ~/ 3)).toSet();
  final rest = [for (final s in middle) if (!top.contains(s)) s];
  final half = rest.length ~/ 2;
  return [...opening, ...rest.take(half), ...middle.where(top.contains), ...rest.skip(half), finale];
}

/// Warm Up: from easy to lively (each kind of energy in its own random order).
List<SetlistSong> _rising(List<SetlistSong> songs, Random random) {
  final out = <SetlistSong>[];
  for (final e in Energy.values) {
    out.addAll([for (final s in songs) if (s.energy == e) s]..shuffle(random));
  }
  return out;
}

bool _sameArtist(SetlistSong a, SetlistSong b) => a.artist.isNotEmpty && a.artist.trim().toLowerCase() == b.artist.trim().toLowerCase();

/// No artist again within [within] songs, where another order allows it: a song too close is swapped with a later one that fits.
/// Only the songs from [from] up to [end] (not included; null: the last) are moved.
List<SetlistSong> spreadArtists(List<SetlistSong> songs, {int within = 3, int from = 1, int? end}) {
  final out = [...songs];
  final stop = end ?? out.length;
  bool clash(int at, SetlistSong s) {
    for (var j = max(0, at - within); j < at; j++) {
      if (_sameArtist(out[j], s)) return true;
    }
    return false;
  }

  for (var i = max(1, from); i < stop; i++) {
    if (!clash(i, out[i])) continue;
    // A later song that fits here, of the same energy if one does (the order of energy stays).
    int? found;
    for (var k = i + 1; k < stop; k++) {
      if (clash(i, out[k])) continue;
      if (out[k].energy == out[i].energy) {
        found = k;
        break;
      }
      found ??= k;
    }
    if (found != null) {
      final s = out[found];
      out[found] = out[i];
      out[i] = s;
    }
  }
  return out;
}

/// Never more than two slow songs in a row: a third changes places with the next song that is not slow, or is left out when
/// there is none.
/// Songs from [end] on (null: none) are not moved.
List<SetlistSong> limitSlowRuns(List<SetlistSong> songs, {int? end}) {
  final out = [...songs];
  var stop = end ?? out.length;
  for (var i = 2; i < stop; i++) {
    if (out[i].energy != Energy.slow || out[i - 1].energy != Energy.slow || out[i - 2].energy != Energy.slow) continue;
    final k = out.indexWhere((s) => s.energy != Energy.slow, i + 1);
    if (k < 0 || k >= stop) {
      // Nothing lively is left to put between them: the third slow song is left out.
      out.removeAt(i);
      stop--;
      i--;
      continue;
    }
    out.insert(i, out.removeAt(k));
  }
  return out;
}
