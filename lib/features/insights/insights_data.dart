import 'package:drift/drift.dart';

import '../../data/database/app_database.dart';

/// One bar or row: a name and a number.
class InsightItem {
  const InsightItem(this.label, this.value, {this.detail = '', this.ids = const []});
  final String label;
  final int value;

  /// A second line (for example the artist of a song).
  final String detail;

  /// The songs it stands for (one for a song's row), so that it can be played.
  final List<int> ids;
}

/// What Insights leaves out: audiobooks, and songs of the genres named here (they are not music).
class InsightsFilter {
  const InsightsFilter({this.audiobooks = false, this.genres = const {}});

  /// Songs that are audiobooks.
  final bool audiobooks;

  /// Genres in lower case.
  final Set<String> genres;

  static const none = InsightsFilter();

  /// What is left out until the owner changes it.
  static const usualGenres = ['Christian', 'Gospel'];

  /// A condition on the `songs` table that holds for what is shown.
  String get sql {
    final parts = [
      if (audiobooks) 'id NOT IN (SELECT song_id FROM audiobooks)',
      if (genres.isNotEmpty)
        "lower(IFNULL(genre, '')) NOT IN (${[for (final g in genres) "'${g.replaceAll("'", "''")}'"].join(', ')})",
    ];
    return parts.isEmpty ? '1 = 1' : parts.join(' AND ');
  }

  bool hides({required String genre, required bool book}) => (audiobooks && book) || genres.contains(genre.trim().toLowerCase());
}

/// How far the music's tags have been cleaned up (Settings > Library > Tag cleanup).
class TagCleanupInsights {
  const TagCleanupInsights({
    this.songs = 0,
    this.complete = 0,
    this.updated = 0,
    this.needsReview = 0,
    this.noMatch = 0,
    this.setAside = 0,
  });

  /// Music, not audiobooks.
  final int songs;

  /// Songs with both an artist and an album.
  final int complete;

  /// Songs changed by an applied batch (an undone batch no longer counts).
  final int updated;

  /// Online suggestions waiting to be looked at.
  final int needsReview;

  /// Songs the online search found nothing for.
  final int noMatch;

  /// Suggestions hidden for good.
  final int setAside;

  double get share => songs == 0 ? 0 : complete / songs;

  /// Nothing was ever searched or changed.
  bool get untouched => updated + needsReview + noMatch + setAside == 0;
}

/// What the library says about itself, worked out on the phone from its own database. Nothing is
/// sent anywhere.
class LibraryInsights {
  const LibraryInsights({
    this.songs = 0,
    this.seconds = 0,
    this.bytes = 0,
    this.favorites = 0,
    this.neverPlayed = 0,
    this.playedThisWeek = 0,
    this.artists = 0,
    this.albums = 0,
    this.genres = const [],
    this.topArtists = const [],
    this.addedByMonth = const [],
    this.mostPlayed = const [],
    this.mostSkipped = const [],
    this.recentlyAdded = const [],
    this.favoriteIds = const [],
    this.neverPlayedIds = const [],
    this.tags = const TagCleanupInsights(),
  });

  /// How far the tags are cleaned up.
  final TagCleanupInsights tags;

  final int songs;
  final int seconds;
  final int bytes;
  final int favorites;
  final int neverPlayed;
  final int playedThisWeek;
  final int artists;
  final int albums;

  /// Songs per genre, the biggest first.
  final List<InsightItem> genres;

  /// Songs per artist, the biggest first.
  final List<InsightItem> topArtists;

  /// Songs added in each of the last twelve months, oldest first (label "2026-11").
  final List<InsightItem> addedByMonth;

  /// Counted since the songs were added, also from before the play history was kept.
  final List<InsightItem> mostPlayed;
  final List<InsightItem> mostSkipped;
  final List<InsightItem> recentlyAdded;

  /// The songs behind the two numbers (audiobooks left out: they are not for a shuffle of songs).
  final List<int> favoriteIds;
  final List<int> neverPlayedIds;

  bool get isEmpty => songs == 0;
}

/// The stretch of time the listening numbers are about.
enum ListenPeriod { week, month, year, all }

extension ListenPeriodX on ListenPeriod {
  String get label => switch (this) {
        ListenPeriod.week => '7 days',
        ListenPeriod.month => '30 days',
        ListenPeriod.year => '12 months',
        ListenPeriod.all => 'All time',
      };
}

/// One step along the time chart: a day, a month or a year.
class ListenBucket {
  const ListenBucket(this.axis, this.name, this.seconds, this.plays);

  /// The short mark under the bar, and the full name.
  final String axis;
  final String name;
  final int seconds;
  final int plays;
}

/// What the play log says about a stretch of time.
class ListeningInsights {
  const ListeningInsights({
    this.recorded = false,
    this.seconds = 0,
    this.plays = 0,
    this.finished = 0,
    this.skippedPlays = 0,
    this.previousSeconds,
    this.buckets = const [],
    this.secondsByHour = const [],
    this.genres = const [],
    this.genreOrder = const [],
    this.topSongs = const [],
    this.topArtists = const [],
    this.skippedSongs = const [],
    this.recent = const [],
  });

  /// Anything at all is in the log (in this stretch or not).
  final bool recorded;
  final int seconds;
  final int plays;

  /// How many ended at the end of the song, and how many were skipped.
  final int finished;
  final int skippedPlays;

  /// Time heard in the stretch of the same length just before; null for all time.
  final int? previousSeconds;

  /// Oldest first, quiet ones included.
  final List<ListenBucket> buckets;

  /// Time heard by the hour a song started in, 0 to 23.
  final List<int> secondsByHour;

  /// Seconds heard per genre, the most first.
  final List<InsightItem> genres;

  /// Every genre by time heard over the whole log: a genre keeps its color from one stretch to another.
  final List<String> genreOrder;

  /// By plays, with the seconds in [InsightItem.detail]'s song; the value is plays.
  final List<InsightItem> topSongs;

  /// Seconds heard per artist, the most first.
  final List<InsightItem> topArtists;

  /// The value is how often it was skipped.
  final List<InsightItem> skippedSongs;

  /// The last songs heard, newest first, each once.
  final List<InsightItem> recent;

  bool get isEmpty => plays == 0;
}

/// Reads the numbers about the library. [now] is for tests.
Future<LibraryInsights> loadInsights(AppDatabase db, {DateTime? now, InsightsFilter filter = InsightsFilter.none}) async {
  final at = now ?? DateTime.now();
  final vis = filter.sql;

  Future<int> one(String sql, [List<Variable> vars = const []]) async =>
      (await db.customSelect(sql, variables: vars).getSingle()).read<int>('c');

  final totals = await db
      .customSelect(
        'SELECT COUNT(*) AS c, IFNULL(SUM(duration_seconds), 0) AS d, '
        'IFNULL(SUM(file_size_bytes), 0) AS b, '
        'SUM(CASE WHEN favorite = 1 THEN 1 ELSE 0 END) AS f, '
        'SUM(CASE WHEN play_count = 0 THEN 1 ELSE 0 END) AS n FROM songs WHERE $vis',
      )
      .getSingle();
  final songs = totals.read<int>('c');
  if (songs == 0) return const LibraryInsights();

  final weekAgo = at.subtract(const Duration(days: 7));
  final playedThisWeek = await one(
    'SELECT COUNT(*) AS c FROM songs WHERE $vis AND last_played_at IS NOT NULL AND last_played_at >= ?',
    [Variable<DateTime>(weekAgo)],
  );
  final artists = await one(
    "SELECT COUNT(DISTINCT lower(IFNULL(artist, ''))) AS c FROM songs WHERE $vis",
  );
  final albums = await one(
    "SELECT COUNT(DISTINCT lower(IFNULL(artist, '')) || '|' || lower(IFNULL(album, ''))) AS c FROM songs WHERE $vis",
  );

  List<InsightItem> items(Iterable<QueryRow> rows) => [
        for (final r in rows)
          InsightItem(
            r.read<String>('name'),
            r.read<int>('n'),
            detail: r.data.containsKey('artist') ? (r.readNullable<String>('artist') ?? '') : '',
            ids: [for (final id in (r.readNullable<String>('ids') ?? '').split(',')) if (id.isNotEmpty) int.parse(id)],
          ),
      ];

  Future<List<InsightItem>> query(String sql) async => items(await db.customSelect(sql).get());

  final genres = await query(
    'SELECT genre AS name, COUNT(*) AS n, GROUP_CONCAT(id) AS ids FROM songs '
    "WHERE $vis AND genre IS NOT NULL AND genre != '' GROUP BY lower(genre) ORDER BY n DESC, name",
  );
  final topArtists = await query(
    'SELECT artist AS name, COUNT(*) AS n, GROUP_CONCAT(id) AS ids FROM songs '
    "WHERE $vis AND artist IS NOT NULL AND artist != '' AND lower(artist) NOT LIKE 'unknown%' "
    'GROUP BY lower(artist) ORDER BY n DESC, name LIMIT 8',
  );

  // The last twelve months, with the quiet ones as zero.
  final firstMonth = DateTime(at.year, at.month - 11);
  final perMonth = <String, int>{
    for (final r in await db
        .customSelect(
          "SELECT strftime('%Y-%m', added_at, 'unixepoch') AS m, COUNT(*) AS n FROM songs "
          'WHERE $vis AND added_at >= ? GROUP BY m',
          variables: [Variable<DateTime>(firstMonth)],
        )
        .get())
      if (r.readNullable<String>('m') != null) r.read<String>('m'): r.read<int>('n'),
  };
  final addedByMonth = [
    for (var i = 0; i < 12; i++)
      () {
        final d = DateTime(firstMonth.year, firstMonth.month + i);
        final key = '${d.year}-${d.month.toString().padLeft(2, '0')}';
        return InsightItem(key, perMonth[key] ?? 0);
      }(),
  ];

  final mostPlayed = await query(
    'SELECT title AS name, play_count AS n, artist, CAST(id AS TEXT) AS ids FROM songs WHERE $vis AND play_count > 0 '
    'ORDER BY play_count DESC, title LIMIT 5',
  );
  final mostSkipped = await query(
    'SELECT title AS name, skip_count AS n, artist, CAST(id AS TEXT) AS ids FROM songs WHERE $vis AND skip_count > 0 '
    'ORDER BY skip_count DESC, title LIMIT 5',
  );
  final recentlyAdded = await query(
    'SELECT title AS name, 0 AS n, artist, CAST(id AS TEXT) AS ids FROM songs WHERE $vis ORDER BY added_at DESC, id DESC LIMIT 5',
  );

  Future<List<int>> ids(String where) async => [
        for (final r in await db
            .customSelect('SELECT id FROM songs WHERE $where AND id NOT IN (SELECT song_id FROM audiobooks) AND $vis '
                'ORDER BY lower(title), id')
            .get())
          r.read<int>('id'),
      ];

  return LibraryInsights(
    songs: songs,
    seconds: totals.read<int>('d'),
    bytes: totals.read<int>('b'),
    favorites: totals.read<int?>('f') ?? 0,
    neverPlayed: totals.read<int?>('n') ?? 0,
    playedThisWeek: playedThisWeek,
    artists: artists,
    albums: albums,
    genres: genres,
    topArtists: topArtists,
    addedByMonth: addedByMonth,
    mostPlayed: mostPlayed,
    mostSkipped: mostSkipped,
    recentlyAdded: recentlyAdded,
    tags: await _tagCleanup(db),
    favoriteIds: await ids('favorite = 1'),
    neverPlayedIds: await ids('play_count = 0'),
  );
}

/// How far the tag cleanup has come, counted as the Tag cleanup screen counts (music only).
Future<TagCleanupInsights> _tagCleanup(AppDatabase db) async {
  Future<int> one(String sql) async => (await db.customSelect(sql).getSingle()).read<int>('c');
  const music = 'file_path IS NOT NULL AND id NOT IN (SELECT song_id FROM audiobooks)';
  const unknownArtist = "(artist IS NULL OR artist = '' OR lower(artist) LIKE 'unknown%')";
  const unknownAlbum = "(album IS NULL OR album = '' OR lower(album) LIKE 'unknown%')";
  Future<int> suggestions(String status) => one(
      "SELECT COUNT(*) AS c FROM tag_suggestions WHERE status = '$status' AND song_id IN (SELECT id FROM songs WHERE $music)");
  return TagCleanupInsights(
    songs: await one('SELECT COUNT(*) AS c FROM songs WHERE $music'),
    complete: await one('SELECT COUNT(*) AS c FROM songs WHERE $music AND NOT $unknownArtist AND NOT $unknownAlbum'),
    updated: await one('SELECT COUNT(DISTINCT song_id) AS c FROM tag_changes WHERE song_id IN (SELECT id FROM songs WHERE $music)'),
    needsReview: await suggestions('new'),
    noMatch: await suggestions('nomatch'),
    setAside: await suggestions('skipped'),
  );
}

const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class _Tally {
  int seconds = 0, plays = 0, skips = 0;
  String name = '', artist = '';
  final ids = <int>{};
}

/// Reads what the play log says about [period], ending [now]. Days and hours are the phone's own.
Future<ListeningInsights> loadListening(AppDatabase db, ListenPeriod period,
    {DateTime? now, InsightsFilter filter = InsightsFilter.none}) async {
  final at = now ?? DateTime.now();
  final rows = [
    for (final r in await db
        .customSelect(
          'SELECT e.started_at AS at, e.heard_seconds AS heard, e.outcome AS outcome, s.id AS id, '
          's.title AS title, s.artist AS artist, s.genre AS genre, '
          'EXISTS (SELECT 1 FROM audiobooks a WHERE a.song_id = s.id) AS book '
          'FROM play_events e LEFT JOIN songs s ON s.id = e.song_id ORDER BY e.started_at DESC, e.id DESC',
        )
        .get())
      if (!filter.hides(genre: r.readNullable<String>('genre') ?? '', book: r.read<int>('book') == 1)) r,
  ];
  if (rows.isEmpty) return const ListeningInsights();

  DateTime when(QueryRow r) => DateTime.fromMillisecondsSinceEpoch(r.read<int>('at') * 1000);

  // Where the stretch starts, and where the one before it did.
  final (DateTime? from, DateTime? before) = switch (period) {
    ListenPeriod.week => (DateTime(at.year, at.month, at.day - 6), DateTime(at.year, at.month, at.day - 13)),
    ListenPeriod.month => (DateTime(at.year, at.month, at.day - 29), DateTime(at.year, at.month, at.day - 59)),
    ListenPeriod.year => (DateTime(at.year, at.month - 11), DateTime(at.year, at.month - 23)),
    ListenPeriod.all => (null, null),
  };

  // All time is shown by months, or by years once there are more than two years of them.
  final oldest = when(rows.last);
  final byYear = period == ListenPeriod.all && (at.year - oldest.year) * 12 + at.month - oldest.month >= 24;
  final byDay = period == ListenPeriod.week || period == ListenPeriod.month;
  String keyOf(DateTime d) => byDay ? '${d.year}-${d.month}-${d.day}' : (byYear ? '${d.year}' : '${d.year}-${d.month}');

  final steps = <(String, String, String)>[]; // key, mark, full name
  if (byDay) {
    final days = period == ListenPeriod.week ? 7 : 30;
    for (var i = 0; i < days; i++) {
      final d = DateTime(from!.year, from.month, from.day + i);
      final weekday = _days[d.weekday - 1];
      steps.add((keyOf(d), days == 7 ? weekday : '${d.day}', '$weekday ${d.day} ${monthNames[d.month - 1]}'));
    }
  } else if (byYear) {
    for (var y = oldest.year; y <= at.year; y++) {
      steps.add(('$y', '$y', '$y'));
    }
  } else {
    var d = from ?? DateTime(oldest.year, oldest.month);
    while (!d.isAfter(at)) {
      steps.add((keyOf(d), monthNames[d.month - 1], '${monthNames[d.month - 1]} ${d.year}'));
      d = DateTime(d.year, d.month + 1);
    }
  }

  final perStep = <String, _Tally>{};
  final songs = <int, _Tally>{};
  final artists = <String, _Tally>{};
  final genres = <String, _Tally>{};
  final everGenre = <String, _Tally>{};
  final hours = List<int>.filled(24, 0);
  final recent = <InsightItem>[];
  var seconds = 0, plays = 0, finished = 0, skipped = 0, previous = 0;

  _Tally add(_Tally t, int heard, int? id) {
    t.seconds += heard;
    t.plays++;
    if (id != null) t.ids.add(id);
    return t;
  }

  for (final r in rows) {
    final d = when(r);
    final heard = r.read<int>('heard');
    final id = r.readNullable<int>('id'); // null: the song has left the library
    final genre = (r.readNullable<String>('genre') ?? '').trim();
    final artist = (r.readNullable<String>('artist') ?? '').trim();
    if (genre.isNotEmpty) {
      add(everGenre.putIfAbsent(genre.toLowerCase(), () => _Tally()..name = genre), heard, id);
    }
    if (from != null && d.isBefore(from)) {
      if (!d.isBefore(before!)) previous += heard;
      continue;
    }
    seconds += heard;
    plays++;
    final outcome = r.read<String>('outcome');
    if (outcome == 'finished') finished++;
    if (outcome == 'skipped') skipped++;
    add(perStep.putIfAbsent(keyOf(d), _Tally.new), heard, id);
    hours[d.hour] += heard;
    if (genre.isNotEmpty) {
      add(genres.putIfAbsent(genre.toLowerCase(), () => _Tally()..name = genre), heard, id);
    }
    if (artist.isNotEmpty && !artist.toLowerCase().startsWith('unknown')) {
      add(artists.putIfAbsent(artist.toLowerCase(), () => _Tally()..name = artist), heard, id);
    }
    if (id != null) {
      final title = r.read<String>('title');
      final first = !songs.containsKey(id);
      final t = add(songs.putIfAbsent(id, () => _Tally()
        ..name = title
        ..artist = artist), heard, id);
      if (outcome == 'skipped') t.skips++;
      if (first && recent.length < 5) recent.add(InsightItem(title, 0, detail: artist, ids: [id]));
    }
  }

  List<_Tally> top(Iterable<_Tally> all, int Function(_Tally) by, [int? most]) {
    final out = [for (final t in all) if (by(t) > 0) t]
      ..sort((a, b) {
        final n = by(b).compareTo(by(a));
        return n != 0 ? n : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return most == null || out.length <= most ? out : out.sublist(0, most);
  }

  InsightItem named(_Tally t, int value) => InsightItem(t.name, value, detail: t.artist, ids: t.ids.toList());

  return ListeningInsights(
    recorded: true,
    seconds: seconds,
    plays: plays,
    finished: finished,
    skippedPlays: skipped,
    previousSeconds: period == ListenPeriod.all ? null : previous,
    buckets: [
      for (final (key, mark, name) in steps)
        ListenBucket(mark, name, perStep[key]?.seconds ?? 0, perStep[key]?.plays ?? 0),
    ],
    secondsByHour: hours,
    genres: [for (final t in top(genres.values, (t) => t.seconds)) named(t, t.seconds)],
    genreOrder: [for (final t in top(everGenre.values, (t) => t.seconds)) t.name.toLowerCase()],
    topSongs: [for (final t in top(songs.values, (t) => t.plays, 5)) named(t, t.plays)],
    topArtists: [for (final t in top(artists.values, (t) => t.seconds, 5)) named(t, t.seconds)],
    skippedSongs: [for (final t in top(songs.values, (t) => t.skips, 5)) named(t, t.skips)],
    recent: recent,
  );
}
