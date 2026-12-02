import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/playback_widgets.dart' show formatTotalTime;
import '../../providers/connection_providers.dart' show playerCoreProvider;
import '../../data/repositories/settings_repository.dart' show SettingsRepository;
import '../../providers/providers.dart';
import '../music/local_music_source.dart';
import 'insights_charts.dart';
import 'insights_data.dart';

const insightsBooksKey = 'insights.leaveAudiobooks';
const insightsGenresKey = 'insights.leaveGenres';

/// The genres Insights leaves out, as the owner wrote them (Christian and Gospel until changed).
Future<List<String>> leftOutGenres(SettingsRepository settings) async {
  final kept = await settings.readValue(insightsGenresKey);
  if (kept == null) return InsightsFilter.usualGenres;
  return [for (final g in kept.split('|')) if (g.trim().isNotEmpty) g.trim()];
}

/// What Insights leaves out: audiobooks (until switched off) and some genres.
final insightsFilterProvider = FutureProvider.autoDispose<InsightsFilter>((ref) async {
  final books = await ref.read(settingsRepositoryProvider).readValue(insightsBooksKey);
  return InsightsFilter(audiobooks: books != '0', genres: {for (final g in await leftOutGenres(ref.read(settingsRepositoryProvider))) g.toLowerCase()});
});

/// What the library says about itself (read on the phone, sent nowhere).
final insightsProvider = FutureProvider.autoDispose<LibraryInsights>(
  (ref) async => loadInsights(ref.watch(databaseProvider), filter: await ref.watch(insightsFilterProvider.future)),
);

final listeningProvider = FutureProvider.autoDispose.family<ListeningInsights, ListenPeriod>(
  (ref, period) async => loadListening(ref.watch(databaseProvider), period, filter: await ref.watch(insightsFilterProvider.future)),
);

/// Plays these songs, starting at [start] (null: the first).
typedef InsightPlay = void Function(List<int> ids, [int? start]);

/// The Insights screen: what was listened to (from the play history), and what is in the library.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  ListenPeriod _period = ListenPeriod.week;

  Future<void> _play(List<int> ids, [int? start]) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    try {
      final core = await ref.read(playerCoreProvider.future);
      await LocalMusicSource(core.library, core.engine).playSongs(ids, startSongId: start);
      say('Playing ${ids.length} song${ids.length == 1 ? '' : 's'}');
    } catch (e) {
      say('$e');
    }
  }

  /// Which genres, and whether audiobooks, Insights leaves out.
  Future<void> _leaveOut() async {
    final settings = ref.read(settingsRepositoryProvider);
    final books = await settings.readValue(insightsBooksKey) != '0';
    final genres = await leftOutGenres(settings);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _LeaveOutDialog(
        books: books,
        genres: genres,
        onChanged: (books, genres) async {
          await settings.writeValue(insightsBooksKey, books ? '1' : '0');
          await settings.writeValue(insightsGenresKey, genres.join('|'));
          ref.invalidate(insightsFilterProvider);
        },
      ),
    );
    ref.invalidate(insightsProvider);
    ref.invalidate(listeningProvider);
  }

  @override
  Widget build(BuildContext context) {
    const failed = Center(child: Text("Couldn't read the library."));
    const loading = Center(child: CircularProgressIndicator());
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Insights'),
          actions: [
            IconButton(
              key: const Key('insights-leave-out'),
              tooltip: 'Leave out of Insights',
              icon: const Icon(Icons.filter_alt_off_rounded),
              onPressed: _leaveOut,
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                ref.invalidate(insightsProvider);
                ref.invalidate(listeningProvider);
              },
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Listening'), Tab(text: 'Library')]),
        ),
        body: TabBarView(
          children: [
            ListeningView(
              period: _period,
              onPeriod: (p) => setState(() => _period = p),
              listening: ref.watch(listeningProvider(_period)).when(
                    loading: () => null,
                    error: (_, __) => const ListeningInsights(),
                    data: (d) => d,
                  ),
              onPlay: _play,
            ),
            ref.watch(insightsProvider).when(
                  loading: () => loading,
                  error: (_, __) => failed,
                  data: (d) => LibraryView(insights: d, onPlay: _play),
                ),
          ],
        ),
      ),
    );
  }
}

/// What Insights leaves out: a switch for audiobooks and the genres, each kept as it is changed.
class _LeaveOutDialog extends StatefulWidget {
  const _LeaveOutDialog({required this.books, required this.genres, required this.onChanged});

  final bool books;
  final List<String> genres;
  final Future<void> Function(bool books, List<String> genres) onChanged;

  @override
  State<_LeaveOutDialog> createState() => _LeaveOutDialogState();
}

class _LeaveOutDialogState extends State<_LeaveOutDialog> {
  late bool _books = widget.books;
  late final List<String> _genres = [...widget.genres];
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _keep() => widget.onChanged(_books, List.of(_genres));

  void _add() {
    final g = _words.text.trim();
    if (g.isEmpty || _genres.any((x) => x.toLowerCase() == g.toLowerCase())) return;
    _words.clear();
    setState(() => _genres.add(g));
    _keep();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Leave out of Insights'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('insights-books'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Audiobooks'),
              value: _books,
              onChanged: (v) {
                setState(() => _books = v);
                _keep();
              },
            ),
            const SizedBox(height: 8),
            Text('Songs of these genres', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final g in _genres)
                  InputChip(
                    key: ValueKey('insights-genre-$g'),
                    label: Text(g),
                    onDeleted: () {
                      setState(() => _genres.remove(g));
                      _keep();
                    },
                  ),
              ],
            ),
            TextField(
              key: const Key('insights-genre-field'),
              controller: _words,
              decoration: InputDecoration(
                hintText: 'Add a genre',
                suffixIcon: IconButton(key: const Key('insights-genre-add'), icon: const Icon(Icons.add_rounded), onPressed: _add),
              ),
              onSubmitted: (_) => _add(),
            ),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}

/// "1 h 5 min", "12 min", or "under a minute".
String listenTime(int seconds) {
  if (seconds > 0 && seconds < 60) return 'under a minute';
  final m = (seconds / 60).round();
  return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
}

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

String _hourName(int hour) => '${hour % 12 == 0 ? 12 : hour % 12} ${hour < 12 ? 'AM' : 'PM'}';

/// "2026-02" as "Feb".
String monthMark(String yearAndMonth) =>
    monthNames[(int.parse(yearAndMonth.substring(yearAndMonth.length - 2)) - 1).clamp(0, 11)];

/// Offers to play a group of songs; touching a row never replaces the queue by surprise.
Future<void> _offer(BuildContext context, String title, List<int> ids, InsightPlay onPlay) async {
  final play = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(ctx).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(_count(ids.length, 'song')),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('insight-play'),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play'),
            ),
          ],
        ),
      ),
    ),
  );
  if (play == true) onPlay(ids);
}

Widget _title(BuildContext context, String title, [String note = '']) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        if (note.isNotEmpty)
          Text(note, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    ),
  );
}

Widget _quiet(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Text(text, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant));
}

/// The first five genres as slices, the rest as "Other".
List<RingSlice> _genreSlices(List<InsightItem> genres, List<String> order, String Function(int value) amount) {
  final shown = genres.take(ringColors.length).toList();
  final rest = genres.skip(ringColors.length).toList();
  final colors = ringColorsFor([for (final g in shown) g.label.toLowerCase()], order);
  return [
    for (var i = 0; i < shown.length; i++)
      (name: shown[i].label, value: shown[i].value.toDouble(), color: colors[i], amount: amount(shown[i].value), ids: shown[i].ids),
    if (rest.isNotEmpty)
      (
        name: 'Other',
        value: rest.fold<double>(0, (s, g) => s + g.value),
        color: ringOtherColor,
        amount: amount(rest.fold<int>(0, (s, g) => s + g.value)),
        ids: [for (final g in rest) ...g.ids],
      ),
  ];
}

/// What was listened to in a stretch of time (apart so it can be tested without a database).
class ListeningView extends StatelessWidget {
  const ListeningView(
      {super.key, required this.period, required this.onPeriod, required this.listening, required this.onPlay});

  final ListenPeriod period;
  final ValueChanged<ListenPeriod> onPeriod;

  /// Null while it is being read.
  final ListeningInsights? listening;
  final InsightPlay onPlay;

  @override
  Widget build(BuildContext context) {
    final d = listening;
    return ListView(
      key: const PageStorageKey('insights-listening'),
      padding: const EdgeInsets.all(16),
      children: [
        if (d != null && !d.recorded)
          _quiet(
              context,
              'Nothing recorded yet. From now on each song you play is noted (when it started, how long you '
              'heard it, how it ended), and this fills in. It stays on this phone; Settings can switch it off or clear it.')
        else ...[
          Wrap(
            spacing: 6,
            children: [
              for (final p in ListenPeriod.values)
                ChoiceChip(
                  key: ValueKey('period-${p.name}'),
                  // Without the tick and the wide sides, all four fit in one row.
                  showCheckmark: false,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                  label: Text(p.label),
                  selected: p == period,
                  onSelected: (_) => onPeriod(p),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (d == null)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (d.isEmpty)
            _quiet(context, 'Nothing played in this time. Choose a longer one.')
          else
            ..._content(context, d),
        ],
      ],
    );
  }

  List<Widget> _content(BuildContext context, ListeningInsights d) {
    final theme = Theme.of(context);
    final ended = d.finished + d.skippedPlays;
    var busiest = 0;
    for (var h = 1; h < d.secondsByHour.length; h++) {
      if (d.secondsByHour[h] > d.secondsByHour[busiest]) busiest = h;
    }
    final unit = switch (period) {
      ListenPeriod.week || ListenPeriod.month => 'day',
      _ => d.buckets.isNotEmpty && d.buckets.first.axis.length == 4 ? 'year' : 'month',
    };
    return [
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(listenTime(d.seconds),
                  key: const Key('listen-total'),
                  style: theme.textTheme.headlineMedium?.copyWith(color: theme.colorScheme.primary)),
              Text([
                _count(d.plays, 'play'),
                if (ended > 0) '${(100 * d.finished / ended).round()}% played to the end',
              ].join(' · ')),
              if (d.previousSeconds != null) ...[const SizedBox(height: 8), _compare(context, d)],
            ],
          ),
        ),
      ),
      _title(context, 'Minutes listened', 'By $unit. Touch a bar for its numbers.'),
      InsightBarChart(
        key: const Key('chart-time'),
        summary: 'Minutes listened by $unit, ${listenTime(d.seconds)} in all',
        bars: [
          for (final b in d.buckets)
            (mark: b.axis, value: b.seconds / 60, tip: '${b.name}\n${listenTime(b.seconds)} · ${_count(b.plays, 'play')}'),
        ],
      ),
      if (d.seconds > 0) ...[
        _title(context, 'When you listen', 'Most from around ${_hourName(busiest)}.'),
        InsightBarChart(
          key: const Key('chart-hours'),
          height: 130,
          summary: 'Minutes listened by hour of the day, most from ${_hourName(busiest)}',
          bars: [
            for (var h = 0; h < d.secondsByHour.length; h++)
              (
                mark: _hourName(h).replaceFirst(' AM', 'a').replaceFirst(' PM', 'p'),
                value: d.secondsByHour[h] / 60,
                tip: '${_hourName(h)}\n${listenTime(d.secondsByHour[h])}',
              ),
          ],
        ),
      ],
      _title(context, 'Genres', d.genres.isEmpty ? '' : 'By time listened. Touch one to play it.'),
      if (d.genres.isEmpty)
        _quiet(context, 'No genres yet.')
      else
        InsightRing(
          key: const Key('chart-genres'),
          center: listenTime(d.genres.fold(0, (s, g) => s + g.value)),
          slices: _genreSlices(d.genres, d.genreOrder, listenTime),
          onTap: (s) => _offer(context, s.name, s.ids, onPlay),
        ),
      _Songs('Top songs', d.topSongs, empty: 'No songs of your library yet.', unit: 'play', onPlay: onPlay),
      _Bars('Top artists', d.topArtists, empty: 'No artists yet.', amount: listenTime, onPlay: onPlay),
      _Songs('Skipped', d.skippedSongs, empty: 'Nothing skipped in this time.', unit: 'skip', onPlay: onPlay),
      _Songs('Recently played', d.recent, empty: 'Nothing yet.', unit: '', onPlay: onPlay),
    ];
  }

  Widget _compare(BuildContext context, ListeningInsights d) {
    final before = d.previousSeconds!;
    final that = 'the ${period.label} before';
    final change = before == 0 ? 0 : (100 * (d.seconds - before) / before).round();
    final (icon, text) = before == 0
        ? (Icons.fiber_new_rounded, 'Nothing in $that')
        : change == 0
            ? (Icons.trending_flat_rounded, 'About the same as $that')
            : change > 0
                ? (Icons.trending_up_rounded, '$change% more than $that')
                : (Icons.trending_down_rounded, '${-change}% less than $that');
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Expanded(child: Text(text, key: const Key('listen-compare'))),
      ],
    );
  }
}

/// What is in the library.
class LibraryView extends StatelessWidget {
  const LibraryView({super.key, required this.insights, required this.onPlay});

  final LibraryInsights insights;
  final InsightPlay onPlay;

  static String _size(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final d = insights;
    if (d.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nothing to show yet. Add your music and the numbers appear here.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final added = d.addedByMonth.fold<int>(0, (s, m) => s + m.value);
    VoidCallback? play(String title, List<int> ids) => ids.isEmpty ? null : () => _offer(context, title, ids, onPlay);
    final stats = [
      _Stat('Songs', '${d.songs}'),
      _Stat('Play time', formatTotalTime(d.seconds), note: '${(d.seconds / 3600).toStringAsFixed(1)} hours'),
      _Stat('Size', d.bytes > 0 ? _size(d.bytes) : '-'),
      _Stat('Artists', '${d.artists}'),
      _Stat('Albums', '${d.albums}'),
      _Stat('Played this week', '${d.playedThisWeek}'),
      _Stat('Favorites', '${d.favorites}', onTap: play('Favorites', d.favoriteIds)),
      _Stat('Never played', '${d.neverPlayed}', onTap: play('Never played', d.neverPlayedIds)),
    ];
    return ListView(
      key: const PageStorageKey('insights-library'),
      padding: const EdgeInsets.all(16),
      children: [
        // As many cards in a row as fit, filling the width.
        LayoutBuilder(
          builder: (context, box) {
            final across = (box.maxWidth / 150).floor().clamp(2, 4);
            final width = (box.maxWidth - 8 * (across - 1)) / across;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final s in stats) SizedBox(width: width, child: s)],
            );
          },
        ),
        _title(context, 'Genres', d.genres.isEmpty ? '' : 'By number of songs. Touch one to play it.'),
        if (d.genres.isEmpty)
          _quiet(context, 'No genres yet. In Settings, "Update tags from files" reads them.')
        else
          InsightRing(
            key: const Key('chart-library-genres'),
            center: _count(d.genres.fold(0, (s, g) => s + g.value), 'song'),
            slices: _genreSlices(d.genres, [for (final g in d.genres) g.label.toLowerCase()], (v) => '$v'),
            onTap: (s) => _offer(context, s.name, s.ids, onPlay),
          ),
        _TagCleanup(d.tags),
        _title(context, 'Songs added, last 12 months', _count(added, 'song')),
        InsightBarChart(
          key: const Key('chart-added'),
          summary: '${_count(added, 'song')} added in the last 12 months',
          bars: [
            for (final m in d.addedByMonth)
              (
                mark: monthMark(m.label),
                value: m.value.toDouble(),
                tip: '${monthMark(m.label)} ${m.label.substring(0, 4)}\n${_count(m.value, 'song')}',
              ),
          ],
        ),
        _Bars('Top artists', d.topArtists, empty: 'No artists yet.', amount: (v) => _count(v, 'song'), onPlay: onPlay),
        _Songs('Most played ever', d.mostPlayed, empty: 'Nothing played yet.', unit: 'play', onPlay: onPlay),
        _Songs('Most skipped ever', d.mostSkipped, empty: 'Nothing skipped yet.', unit: 'skip', onPlay: onPlay),
        _Songs('Recently added', d.recentlyAdded, empty: 'No songs yet.', unit: '', onPlay: onPlay),
      ],
    );
  }
}

/// How far the tag cleanup has come: a bar for the songs with artist and album, and the counts of what
/// was updated, waits for a look and found no match.
class _TagCleanup extends StatelessWidget {
  const _TagCleanup(this.tags);
  final TagCleanupInsights tags;

  @override
  Widget build(BuildContext context) {
    if (tags.songs == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final percent = (tags.share * 100).floor();
    final counts = [
      _Stat('Updated', '${tags.updated}', note: 'by a cleanup'),
      _Stat('Needs review', '${tags.needsReview}', note: 'suggestions waiting'),
      _Stat('No match', '${tags.noMatch}', note: 'found online'),
    ];
    return Column(
      key: const Key('insights-tag-cleanup'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, 'Tag cleanup', 'Settings > Library > Tag cleanup'),
        Semantics(
          label: '${tags.complete} of ${tags.songs} songs have an artist and an album, $percent percent',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(key: const Key('tag-progress'), value: tags.share, minHeight: 12),
          ),
        ),
        const SizedBox(height: 6),
        Text('${tags.complete} of ${tags.songs} songs have an artist and an album ($percent%)', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final width = (box.maxWidth - 16) / 3;
            return Wrap(spacing: 8, runSpacing: 8, children: [for (final s in counts) SizedBox(width: width, child: s)]);
          },
        ),
        if (tags.untouched)
          _quiet(context, 'Nothing searched or changed yet. Tag cleanup in Settings fills the missing tags.')
        else if (tags.setAside > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${tags.setAside} set aside for good.', style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.note = '', this.onTap});
  final String label;
  final String value;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey('stat-$label'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value, style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary)),
                    ),
                  ),
                  if (onTap != null) Icon(Icons.play_circle_outline_rounded, size: 18, color: theme.colorScheme.primary),
                ],
              ),
              Text(label, style: theme.textTheme.bodySmall),
              // Every card is as tall as the one with a second line.
              Text(note, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Songs, numbered; touching one plays the list from there.
class _Songs extends StatelessWidget {
  const _Songs(this.title, this.items, {required this.empty, required this.unit, required this.onPlay});

  final String title;
  final List<InsightItem> items;
  final String empty;
  final String unit;
  final InsightPlay onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ids = [for (final i in items) ...i.ids];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, title),
        if (items.isEmpty) _quiet(context, empty),
        for (var n = 0; n < items.length; n++)
          InkWell(
            key: ValueKey('song-$title-${items[n].label}'),
            onTap: items[n].ids.isEmpty ? null : () => onPlay(ids, items[n].ids.first),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(width: 24, child: Text('${n + 1}', style: theme.textTheme.labelMedium)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(items[n].label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (items[n].detail.isNotEmpty)
                          Text(items[n].detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (unit.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(_count(items[n].value, unit), style: theme.textTheme.labelMedium),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Names with a bar as long as their number compared with the biggest; touching one offers to play it.
class _Bars extends StatelessWidget {
  const _Bars(this.title, this.items, {required this.empty, required this.amount, required this.onPlay});

  final String title;
  final List<InsightItem> items;
  final String empty;
  final String Function(int value) amount;
  final InsightPlay onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final biggest = items.fold<int>(1, (m, i) => i.value > m ? i.value : m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, title),
        if (items.isEmpty) _quiet(context, empty),
        for (final i in items)
          InkWell(
            key: ValueKey('row-$title-${i.label}'),
            onTap: i.ids.isEmpty ? null : () => _offer(context, i.label, i.ids, onPlay),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(i.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      Text(amount(i.value), style: theme.textTheme.labelMedium),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      key: ValueKey('bar-$title-${i.label}'),
                      value: i.value / biggest,
                      minHeight: 6,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
