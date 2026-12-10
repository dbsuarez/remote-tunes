/// The panels of the karaoke party stage: the host panel (queue and songs), the song keypad, the invitation with the QR code,
/// and the pages for the singers and the settings. Dark, with a pink accent, to sit beside the stage picture.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_prefs.dart';
import 'karaoke_playlists.dart';
import 'lyric_font.dart';
import 'karaoke_reservations.dart';
import 'karaoke_session.dart' show karaokeWhenLockedKey;
import 'party_rules.dart';
import 'party_server.dart';
import 'score_sound.dart';
import 'song_reports.dart';
import 'stage_backdrop.dart' show StageLayout;

const partyPink = Color(0xFFE5195E);
const partyPanel = Color(0xFF1B1B20);
const partyKey = Color(0xFF303036);

/// Dark colours with the pink accent, for what sits in a panel (so text fields, switches and tabs match).
ThemeData partyTheme(BuildContext context) {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: partyPink, secondary: partyPink, surface: partyPanel),
    scaffoldBackgroundColor: partyPanel,
    dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF1F1F25)),
    tabBarTheme: const TabBarThemeData(indicatorColor: partyPink, labelColor: partyPink, unselectedLabelColor: Colors.white60),
  );
}

String padNumber(int n) => n.toString().padLeft(6, '0');

// ---------------------------------------------------------------------------------------------------------------------
// The host panel
// ---------------------------------------------------------------------------------------------------------------------

enum _Sort { number, title, artist }

class PartyHostPanel extends StatefulWidget {
  const PartyHostPanel({
    super.key,
    required this.rules,
    required this.reservations,
    required this.songs,
    required this.songOf,
    required this.now,
    required this.onReserve,
    required this.onEnd,
    this.onSounds,
    this.onReport,
    this.onTv,
    this.tvName,
    this.onLists,
    this.onRemote,
  });

  /// Shows the link for the host's page on a second phone (null: not offered).
  final VoidCallback? onRemote;

  /// Opens the playlists to drop one into the queue (null: not offered).
  final VoidCallback? onLists;

  /// Connects to a TV, or puts the sound back on this phone (null: not offered). [tvName] is the TV that is connected.
  final VoidCallback? onTv;
  final String? tvName;

  /// The host says the song being sung is wrong (the reason); null: not offered.
  final void Function(String reason)? onReport;

  /// Opens the choice of sounds (null: not offered).
  final VoidCallback? onSounds;

  final PartyRules rules;
  final KaraokeReservations reservations;

  /// Every song, for the list and its search.
  final List<PartySong> songs;

  /// The song a reserved path stands for.
  final PartySong? Function(String path) songOf;

  /// What is being sung now (null: nothing): the title and the singer.
  final ValueListenable<({String title, String singer})?> now;

  /// The host reserves [song] (the stage says what came of it).
  final void Function(PartySong song) onReserve;
  final VoidCallback onEnd;

  @override
  State<PartyHostPanel> createState() => _PartyHostPanelState();
}

class _PartyHostPanelState extends State<PartyHostPanel> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  _Sort _sort = _Sort.number;
  String _words = '';
  List<PartySong> _shown = const [];
  final Map<_Sort, List<PartySong>> _sorted = {};

  @override
  void initState() {
    super.initState();
    _refilter();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  List<PartySong> _inOrder(_Sort sort) => _sorted.putIfAbsent(sort, () {
        final list = [...widget.songs];
        switch (sort) {
          case _Sort.number:
            list.sort((a, b) => a.number.compareTo(b.number));
          case _Sort.title:
            list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
          case _Sort.artist:
            list.sort((a, b) {
              final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
              return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
            });
        }
        return list;
      });

  void _refilter() {
    final words = _words.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final all = _inOrder(_sort);
    _shown = words.isEmpty ? all : [for (final s in all) if (words.every('${s.title} ${s.artist} ${padNumber(s.number)} ${s.number}'.toLowerCase().contains)) s];
  }

  Future<void> _askName() async {
    final rules = widget.rules;
    final controller = TextEditingController(text: rules.hostName);
    final names = [for (final s in rules.everyone) s.name];
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: const Text('SINGING AS'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Songs you reserve go under this name.'),
                const SizedBox(height: 8),
                TextField(key: const Key('hp-as-field'), controller: controller, maxLength: 20, decoration: const InputDecoration(hintText: 'A name')),
                Wrap(spacing: 8, children: [for (final n in names) ActionChip(label: Text(n), onPressed: () => Navigator.pop(ctx, n))]),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
            TextButton(key: const Key('hp-as-ok'), onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('OK')),
          ],
        ),
      ),
    );
    controller.dispose();
    if (chosen != null) widget.rules.setHostName(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final theme = partyTheme(context);
    return Theme(
      data: theme,
      child: Material(
        color: partyPanel,
        child: SafeArea(
          right: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
                child: Row(
                  children: [
                    const Expanded(child: Text('HOST PANEL', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
                    if (widget.onRemote != null) IconButton(key: const Key('hp-remote'), tooltip: 'Host remote (second phone)', icon: const Icon(Icons.settings_remote_rounded), onPressed: widget.onRemote),
                    if (widget.onLists != null) IconButton(key: const Key('hp-lists'), tooltip: 'Playlists', icon: const Icon(Icons.queue_music_rounded), onPressed: widget.onLists),
                    if (widget.onTv != null)
                      IconButton(key: const Key('hp-tv'), tooltip: widget.tvName == null ? 'Sing on a TV' : 'On ${widget.tvName}: tap to sing on this phone again', icon: Icon(widget.tvName == null ? Icons.cast_rounded : Icons.cast_connected_rounded, color: widget.tvName == null ? null : partyPink), onPressed: widget.onTv),
                    IconButton(key: const Key('hp-singers'), tooltip: 'Singers', icon: const Icon(Icons.people_outline_rounded), onPressed: () => showSingers(context, widget.rules)),
                    IconButton(key: const Key('hp-settings'), tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: () => showPartySettings(context, widget.rules, onSounds: widget.onSounds)),
                  ],
                ),
              ),
              TabBar(
                controller: _tabs,
                tabs: const [Tab(key: Key('hp-tab-queue'), text: 'QUEUE'), Tab(key: Key('hp-tab-songs'), text: 'SONGS')],
              ),
              Expanded(child: TabBarView(controller: _tabs, children: [_queue(context), _songs(context)])),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reportDialog(BuildContext context) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: SimpleDialog(
          title: const Text('WHAT IS WRONG?'),
          children: [for (final r in reportReasons) SimpleDialogOption(key: Key('report-$r'), onPressed: () => Navigator.pop(ctx, r), child: Text(r, style: const TextStyle(fontSize: 18)))],
        ),
      ),
    );
    if (reason != null) widget.onReport?.call(reason);
  }

  Widget _queue(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.reservations, widget.rules]),
      builder: (context, _) {
        final items = widget.reservations.items;
        final fair = widget.rules.mode == QueueMode.fair;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ValueListenableBuilder<({String title, String singer})?>(
                  valueListenable: widget.now,
                  builder: (_, now, __) => Row(
                    children: [
                      Expanded(
                        child: Text(
                          now == null ? 'Host: ${widget.rules.hostName} • Nothing playing' : 'Now: ${now.title} • ${now.singer}',
                          key: const Key('hp-now'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (now != null && widget.onReport != null)
                        IconButton(key: const Key('hp-report'), tooltip: 'Report this song', icon: const Icon(Icons.flag_outlined), onPressed: () => _reportDialog(context)),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text(fair ? 'NEXT • fair queue' : 'NEXT', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700, letterSpacing: 1))),
                  if (items.isNotEmpty) TextButton(key: const Key('hp-clear'), onPressed: widget.reservations.clear, child: const Text('CLEAR')),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 0), child: Align(alignment: Alignment.topLeft, child: Text('No one queued yet. Tap SONGS to add one.', key: Key('hp-empty'), style: TextStyle(color: Colors.white60, fontSize: 15))))
                  : ListView.builder(
                      key: const Key('hp-queue'),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final path = items[i];
                        final song = widget.songOf(path);
                        final by = widget.reservations.singerOf(path) ?? widget.rules.hostName;
                        return ListTile(
                          key: ValueKey('hp-queue-$i'),
                          dense: true,
                          leading: CircleAvatar(radius: 14, backgroundColor: i == 0 ? partyPink : partyKey, child: Text('${i + 1}', style: const TextStyle(fontSize: 13, color: Colors.white))),
                          title: Text(song?.title ?? path, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(by, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!fair && i > 0) IconButton(key: ValueKey('hp-up-$i'), tooltip: 'Move up', icon: const Icon(Icons.arrow_upward_rounded, size: 20), onPressed: () => widget.reservations.moveUp(i)),
                              IconButton(key: ValueKey('hp-remove-$i'), tooltip: 'Take out', icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => widget.reservations.removeAt(i)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  key: const Key('hp-end'),
                  style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFE53935), side: const BorderSide(color: Color(0xFFE57373)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  onPressed: widget.onEnd,
                  child: const Text('End Session', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _songs(BuildContext context) {
    Widget chip(_Sort sort, String label) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            key: Key('hp-sort-${sort.name}'),
            label: Text(label),
            selected: _sort == sort,
            showCheckmark: false,
            selectedColor: partyPink,
            labelStyle: TextStyle(color: _sort == sort ? Colors.white : Colors.white70, fontWeight: FontWeight.w700),
            onSelected: (_) => setState(() {
              _sort = sort;
              _refilter();
            }),
          ),
        );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            key: const Key('hp-search'),
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search title, artist or number',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _words.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('hp-search-clear'),
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() {
                        _search.clear();
                        _words = '';
                        _refilter();
                      }),
                    ),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFF141418),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
            onChanged: (v) => setState(() {
              _words = v;
              _refilter();
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 0),
          child: ListenableBuilder(
            listenable: widget.rules,
            builder: (_, __) => Row(
              children: [
                const Icon(Icons.mic_rounded, size: 18, color: Colors.white60),
                const SizedBox(width: 6),
                Flexible(
                  child: InkWell(
                    key: const Key('hp-as'),
                    onTap: _askName,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(child: Text('Singing as ${widget.rules.hostName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70))),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_rounded, size: 14, color: Colors.white60),
                      ]),
                    ),
                  ),
                ),
                const Spacer(),
                Text('${_shown.length} songs', key: const Key('hp-count'), style: const TextStyle(color: Colors.white60)),
              ],
            ),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 4), child: Row(children: [chip(_Sort.number, 'No.'), chip(_Sort.title, 'Title'), chip(_Sort.artist, 'Artist')])),
        Expanded(
          child: ListView.builder(
            key: const Key('hp-songs'),
            itemExtent: 64,
            itemCount: _shown.length,
            itemBuilder: (_, i) {
              final s = _shown[i];
              return InkWell(
                key: ValueKey('hp-song-${s.number}'),
                onTap: () => widget.onReserve(s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 84,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: partyPink.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                        child: Text(padNumber(s.number), style: const TextStyle(color: partyPink, fontWeight: FontWeight.w800, fontSize: 15)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            if (s.artist.isNotEmpty) Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60)),
                          ],
                        ),
                      ),
                      IconButton(key: ValueKey('hp-add-${s.number}'), tooltip: 'Reserve', icon: const Icon(Icons.add_circle_rounded, color: partyPink, size: 30), onPressed: () => widget.onReserve(s)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// The singers
// ---------------------------------------------------------------------------------------------------------------------

/// The night's scores: the singers ranked by their average score.
Future<void> showLeaderboard(BuildContext context, PartyRules rules, {String title = 'LEADERBOARD'}) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: Text(title, textAlign: TextAlign.center, style: const TextStyle(color: partyPink, fontWeight: FontWeight.w900, letterSpacing: 3)),
          content: SizedBox(
            width: 420,
            child: () {
              final rows = rules.leaderboard();
              if (rows.isEmpty) return const Text('No one has been scored yet.', key: Key('lb-empty'));
              const medals = [Color(0xFFFFC107), Color(0xFFB0BEC5), Color(0xFFCD7F32)];
              return ListView(
                key: const Key('lb-list'),
                shrinkWrap: true,
                children: [
                  for (var i = 0; i < rows.length; i++)
                    Padding(
                      key: ValueKey('lb-row-${rows[i].name}'),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(width: 34, child: Text('${i + 1}', style: TextStyle(color: i < 3 ? medals[i] : Colors.white54, fontSize: 22, fontWeight: FontWeight.w900))),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(rows[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                Text('${rows[i].sung} song${rows[i].sung == 1 ? '' : 's'} • best ${rows[i].best}', style: const TextStyle(color: Colors.white54, fontSize: 13)),
                              ],
                            ),
                          ),
                          Text('${rows[i].average}', style: const TextStyle(color: partyPink, fontSize: 28, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ),
                ],
              );
            }(),
          ),
          actions: [TextButton(key: const Key('lb-close'), onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
        ),
      ),
    );

/// The saved playlists as set lists: tapping one drops its songs into the queue; the waiting songs can be saved as a new one.
Future<void> showPartyPlaylists(
  BuildContext context, {
  required KaraokePlaylists playlists,
  required List<String> waiting,
  required String Function(String path) labelOf,
  required void Function(List<String> paths) onAdd,
}) async {
  await playlists.load();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => Theme(
      data: partyTheme(ctx),
      child: StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('SET LISTS'),
          content: SizedBox(
            width: 420,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (playlists.lists.isEmpty) const Text('No playlists yet. Save the waiting songs as one, or make one in the song list.', key: Key('pl-empty')),
                for (final l in playlists.lists)
                  ListTile(
                    key: ValueKey('pl-${l.id}'),
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${l.songs.length} song${l.songs.length == 1 ? '' : 's'}${l.songs.isEmpty ? '' : ' • ${labelOf(l.songs.first)}…'}'),
                    trailing: const Icon(Icons.playlist_add_rounded),
                    onTap: () {
                      onAdd(l.songs);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          ),
          actions: [
            if (waiting.isNotEmpty)
              TextButton(
                key: const Key('pl-save'),
                onPressed: () async {
                  final name = await _askName(ctx);
                  if (name == null) return;
                  await playlists.create(name, waiting);
                  setState(() {});
                },
                child: const Text('SAVE THE QUEUE'),
              ),
            TextButton(key: const Key('pl-close'), onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE')),
          ],
        ),
      ),
    ),
  );
}

Future<String?> _askName(BuildContext context) async {
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => Theme(
      data: partyTheme(ctx),
      child: AlertDialog(
        title: const Text('NAME THE SET LIST'),
        content: TextField(key: const Key('pl-name'), controller: controller, autofocus: true, decoration: const InputDecoration(hintText: 'Friday night')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
          TextButton(key: const Key('pl-name-ok'), onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('SAVE')),
        ],
      ),
    ),
  );
  controller.dispose();
  return name == null || name.isEmpty ? null : name;
}

/// The songs reported as wrong (kept in RemoteTunes/song_reports.txt).
Future<void> showReportedSongs(BuildContext context) async {
  final reports = await SongReports.instance.read();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => Theme(
      data: partyTheme(ctx),
      child: AlertDialog(
        title: const Text('REPORTED SONGS'),
        content: SizedBox(
          width: 420,
          child: reports.isEmpty
              ? const Text('Nothing reported.', key: Key('reports-empty'))
              : ListView(
                  key: const Key('reports-list'),
                  shrinkWrap: true,
                  children: [
                    for (final r in reports.reversed)
                      ListTile(
                        dense: true,
                        title: Text('${padNumber(r.number)} – ${r.title}${r.artist.isEmpty ? '' : ' – ${r.artist}'}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${r.reason} • ${r.by} • ${r.when}'),
                      ),
                  ],
                ),
        ),
        actions: [
          if (reports.isNotEmpty)
            TextButton(
              key: const Key('reports-clear'),
              onPressed: () async {
                await SongReports.instance.clear();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('CLEAR'),
            ),
          TextButton(key: const Key('reports-close'), onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE')),
        ],
      ),
    ),
  );
}

Future<void> showSingers(BuildContext context, PartyRules rules) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: const Text('SINGERS'),
          content: SizedBox(
            width: 380,
            child: ListenableBuilder(
              listenable: rules,
              builder: (_, __) {
                final all = rules.everyone;
                if (all.length < 2) return const Text('No one has joined yet.', key: Key('singers-empty'));
                return ListView(
                  key: const Key('singers-list'),
                  shrinkWrap: true,
                  children: [
                    for (final s in all)
                      ListTile(
                        key: ValueKey('singer-${s.name}'),
                        dense: true,
                        leading: const Icon(Icons.mic_rounded),
                        title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('Sang ${s.sung} • waiting ${rules.reservations.waitingOf(s.name)}${s.scores.isEmpty ? '' : ' • last score ${s.scores.last}'}'),
                      ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(key: const Key('singers-leaderboard'), onPressed: () => showLeaderboard(ctx, rules), child: const Text('LEADERBOARD')),
            TextButton(key: const Key('singers-close'), onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE')),
          ],
        ),
      ),
    );

// ---------------------------------------------------------------------------------------------------------------------
// The settings
// ---------------------------------------------------------------------------------------------------------------------

/// The settings of Karaoke: how it starts and sounds, then the party's queue, scoring and backgrounds. [onSounds] opens the
/// choice of sounds (the dialog closes first).
Future<void> showPartySettings(BuildContext context, PartyRules rules, {VoidCallback? onSounds}) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: const Text('SETTINGS'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _KaraokeSection(
                    onSounds: onSounds == null
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            onSounds();
                          },
                  ),
                  const SizedBox(height: 12),
                  _PartySettings(rules: rules),
                ],
              ),
            ),
          ),
          actions: [TextButton(key: const Key('ps-close'), onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
        ),
      ),
    );

/// How Karaoke as a whole behaves: opening on the party screen, playing with the phone locked, and the sounds.
class _KaraokeSection extends StatefulWidget {
  const _KaraokeSection({this.onSounds});

  final VoidCallback? onSounds;

  @override
  State<_KaraokeSection> createState() => _KaraokeSectionState();
}

class _KaraokeSectionState extends State<_KaraokeSection> {
  bool _startParty = true;
  bool _locked = false;
  bool _tvBgv = true;
  bool _tvSend = false;
  bool _tvScroll = false;
  String _score = '';
  String _cheer = '';

  @override
  void initState() {
    super.initState();
    startInPartyMode().then((v) async {
      var locked = false;
      try {
        locked = (await SharedPreferences.getInstance()).getBool(karaokeWhenLockedKey) ?? false;
      } catch (_) {}
      final tv = await tvBgvSettings();
      final scroll = (await tvLook())['l'] == StageLayout.scroll.name;
      final score = await chosenScoreSound();
      final cheer = await cheerSounds.chosen();
      if (mounted) {
        setState(() {
          _score = score;
          _cheer = cheer;
          _startParty = v;
          _locked = locked;
          _tvBgv = tv.use;
          _tvSend = tv.send;
          _tvScroll = scroll;
        });
      }
    });
  }

  String _labelOf(SoundFolder source, String choice, String folderName) {
    if (choice == scoreSoundNone) return 'None';
    final files = source.files();
    if (files.isEmpty) return 'No sounds in RemoteTunes/$folderName';
    return files.contains(choice) ? choice : '${files.first} (first one)';
  }

  String get _scoreLabel => _labelOf(scoreSounds, _score, 'Score');
  String get _cheerLabel => _labelOf(cheerSounds, _cheer, 'Applause');

  /// A choice of one of the sounds of a folder (with a button to listen to each), or none. Returns what was picked.
  Future<String?> _pickSound(String title, SoundFolder source, String current) async {
    final files = source.files();
    final preview = ScoreSound(source: source);
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final name in files)
            ListTile(
              key: Key('score-$name'),
              leading: Icon(name == current || (current != scoreSoundNone && !files.contains(current) && name == files.first) ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: partyPink),
              title: Text(name),
              trailing: IconButton(
                key: Key('score-play-$name'),
                tooltip: 'Listen',
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: () => preview.playFile('${source.folder}/$name'),
              ),
              onTap: () => Navigator.pop(context, name),
            ),
          if (files.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Put sounds (.mp3, .wav, .ogg, .m4a) in that folder of RemoteTunes.')),
          ListTile(
            key: const Key('score-none'),
            leading: Icon(current == scoreSoundNone ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: partyPink),
            title: const Text('None'),
            onTap: () => Navigator.pop(context, scoreSoundNone),
          ),
        ],
      ),
    );
    await preview.dispose();
    return picked;
  }

  Future<void> _pickScoreSound() async {
    final picked = await _pickSound('Score sound', scoreSounds, _score);
    if (picked == null) return;
    await scoreSounds.choose(picked);
    if (mounted) setState(() => _score = picked);
  }

  Future<void> _pickCheerSound() async {
    final picked = await _pickSound('Cheer sound', cheerSounds, _cheer);
    if (picked == null) return;
    await cheerSounds.choose(picked);
    if (mounted) setState(() => _cheer = picked);
  }

  Future<void> _set(String key, bool v) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, v);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Karaoke', style: TextStyle(color: partyPink, fontWeight: FontWeight.w800, letterSpacing: 1)),
        SwitchListTile(
          key: const Key('ks-start-party'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Start on Party Mode'),
          subtitle: const Text('Opening Karaoke goes straight to the party screen. Off: the list of songs.', style: TextStyle(color: Colors.white60)),
          value: _startParty,
          activeThumbColor: partyPink,
          onChanged: (v) {
            setState(() => _startParty = v);
            _set(karaokeStartPartyKey, v);
          },
        ),
        SwitchListTile(
          key: const Key('ks-locked'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Keep playing when the phone is locked'),
          subtitle: const Text('Off: the song waits until you come back.', style: TextStyle(color: Colors.white60)),
          value: _locked,
          activeThumbColor: partyPink,
          onChanged: (v) {
            setState(() => _locked = v);
            _set(karaokeWhenLockedKey, v);
          },
        ),
        SwitchListTile(
          key: const Key('ks-tv-bgv'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Background videos on the TV'),
          subtitle: const Text('The videos of RemoteTunes/BGV play behind the words on the TV too, a new one with each song.', style: TextStyle(color: Colors.white60)),
          value: _tvBgv,
          activeThumbColor: partyPink,
          onChanged: (v) {
            setState(() => _tvBgv = v);
            _set(karaokeTvBgvKey, v);
          },
        ),
        if (_tvBgv)
          SwitchListTile(
            key: const Key('ks-tv-bgv-send'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Send the videos to the TV'),
            subtitle: const Text('Off: the TV plays each video from the phone as it goes. On: the TV first keeps a copy (the first time takes longer, then it needs no Wi-Fi).', style: TextStyle(color: Colors.white60)),
            value: _tvSend,
            activeThumbColor: partyPink,
            onChanged: (v) {
              setState(() => _tvSend = v);
              _set(karaokeTvBgvSendKey, v);
            },
          ),
        SwitchListTile(
          key: const Key('ks-tv-scroll'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Whole song on the TV'),
          subtitle: const Text('Off: two rows of words at the bottom of the TV. On: all the words, scrolling. It shows from the next song.', style: TextStyle(color: Colors.white60)),
          value: _tvScroll,
          activeThumbColor: partyPink,
          onChanged: (v) {
            setState(() => _tvScroll = v);
            _set(karaokeTvScrollKey, v);
          },
        ),
        ListTile(
          key: const Key('ks-lyric-font'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.text_fields_rounded),
          title: const Text('Lyrics font'),
          subtitle: FutureBuilder<String>(future: lyricFontLabel(), builder: (_, s) => Text('The letters of the words. ${s.data ?? ''}', style: const TextStyle(color: Colors.white60))),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            await showLyricFontDialog(context);
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          key: const Key('ks-reports'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Reported songs'),
          subtitle: const Text('Songs that guests or you said were wrong, to fix later.', style: TextStyle(color: Colors.white60)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showReportedSongs(context),
        ),
        ListTile(
          key: const Key('ks-cheer-sound'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.celebration_outlined),
          title: const Text('Cheer sound'),
          subtitle: Text('After a score of 80 or more. $_cheerLabel', style: const TextStyle(color: Colors.white60)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _pickCheerSound,
        ),
        ListTile(
          key: const Key('ks-score-sound'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.celebration_rounded),
          title: const Text('Score sound'),
          subtitle: Text(_scoreLabel, style: const TextStyle(color: Colors.white60)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _pickScoreSound,
        ),
        if (widget.onSounds != null)
          ListTile(
            key: const Key('ks-sounds'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.piano_rounded),
            title: const Text('Sounds'),
            subtitle: const Text('The sound font the songs are played with.', style: TextStyle(color: Colors.white60)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: widget.onSounds,
          ),
      ],
    );
  }
}

class _PartySettings extends StatelessWidget {
  const _PartySettings({required this.rules});

  final PartyRules rules;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rules,
      builder: (context, _) {
        Widget stepper({required String label, required String help, required String value, required Key minus, required Key plus, required Key valueKey, required VoidCallback onMinus, required VoidCallback onPlus}) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: Text(help, style: const TextStyle(color: Colors.white60)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(key: minus, icon: const Icon(Icons.remove_circle_outline_rounded), onPressed: onMinus),
                SizedBox(width: 64, child: Text(value, key: valueKey, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
                IconButton(key: plus, icon: const Icon(Icons.add_circle_outline_rounded), onPressed: onPlus),
              ]),
            );
        Widget toggle(Key key, String label, String help, bool value, ValueChanged<bool> on) => SwitchListTile(
              key: key,
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: Text(help, style: const TextStyle(color: Colors.white60)),
              value: value,
              activeThumbColor: partyPink,
              onChanged: (v) {
                on(v);
                rules.changed();
              },
            );
        final limit = rules.limit;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Queue', style: TextStyle(color: partyPink, fontWeight: FontWeight.w800, letterSpacing: 1)),
            const SizedBox(height: 8),
            SegmentedButton<QueueMode>(
              key: const Key('ps-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: QueueMode.fair, label: Text('Fair queue', key: Key('ps-mode-fair'))),
                ButtonSegment(value: QueueMode.normal, label: Text('Normal queue', key: Key('ps-mode-normal'))),
              ],
              selected: {rules.mode},
              onSelectionChanged: (v) => rules.setMode(v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                rules.mode == QueueMode.fair ? 'Everyone gets a turn before anyone sings again: whoever has sung fewest goes first.' : 'Songs are sung strictly in the order they were reserved.',
                key: const Key('ps-mode-help'),
                style: const TextStyle(color: Colors.white60),
              ),
            ),
            stepper(
              label: 'Reservation limit',
              help: 'Songs one singer can have waiting.',
              value: limit < 0 ? 'No limit' : '$limit',
              minus: const Key('ps-limit-minus'),
              plus: const Key('ps-limit-plus'),
              valueKey: const Key('ps-limit-value'),
              onMinus: () {
                rules.limit = limit <= 1 ? -1 : limit - 1;
                rules.changed();
              },
              onPlus: () {
                rules.limit = limit < 0 ? 1 : (limit >= 10 ? 10 : limit + 1);
                rules.changed();
              },
            ),
            stepper(
              label: 'Cooldown',
              help: 'Seconds to wait after singing before reserving again.',
              value: rules.cooldown == 0 ? 'None' : '${rules.cooldown} s',
              minus: const Key('ps-cooldown-minus'),
              plus: const Key('ps-cooldown-plus'),
              valueKey: const Key('ps-cooldown-value'),
              onMinus: () {
                rules.cooldown = (rules.cooldown - 15).clamp(0, 300);
                rules.changed();
              },
              onPlus: () {
                rules.cooldown = (rules.cooldown + 15).clamp(0, 300);
                rules.changed();
              },
            ),
            toggle(const Key('ps-dups'), 'Prevent duplicates', 'A singer cannot reserve the same song twice.', rules.preventDuplicates, (v) => rules.preventDuplicates = v),
            toggle(const Key('ps-first'), 'Allow FIRST', 'The host can put a song at the front of the queue.', rules.allowFirst, (v) => rules.allowFirst = v),
            toggle(const Key('ps-speak'), 'Speak the numbers', 'Each number tapped is said aloud while no song is playing or waiting.', rules.speakNumbers, (v) => rules.speakNumbers = v),
            toggle(const Key('ps-countdown'), 'Countdown 3-2-1', 'Three seconds of 3, 2, 1 on the stage before a song starts.', rules.countdown, (v) => rules.countdown = v),
            toggle(const Key('ps-end-at-words'), 'Score right after the last words', 'A few seconds after the last words the song ends and the score shows. Off: it waits for the music file to end (some files play on a long time).', rules.endAtWords, (v) => rules.endAtWords = v),
            stepper(
              label: 'Score shows after',
              help: 'How long after the song ends the score card comes.',
              value: rules.scoreDelay == 0 ? 'At once' : '${rules.scoreDelay} s',
              minus: const Key('ps-score-delay-minus'),
              plus: const Key('ps-score-delay-plus'),
              valueKey: const Key('ps-score-delay-value'),
              onMinus: () {
                final i = PartyRules.scoreDelays.indexOf(rules.scoreDelay);
                rules.scoreDelay = PartyRules.scoreDelays[i <= 0 ? 0 : i - 1];
                rules.changed();
              },
              onPlus: () {
                final i = PartyRules.scoreDelays.indexOf(rules.scoreDelay);
                rules.scoreDelay = PartyRules.scoreDelays[i < 0 ? 0 : (i >= PartyRules.scoreDelays.length - 1 ? i : i + 1)];
                rules.changed();
              },
            ),
            toggle(const Key('ps-announce'), 'Announce the next singer', 'Before each song the stage shows "Next up: singer, song".', rules.announce, (v) => rules.announce = v),
            if (rules.announce) toggle(const Key('ps-announce-speak'), 'Say it aloud', 'The phone\'s own voice reads the announcement.', rules.announceSpeak, (v) => rules.announceSpeak = v),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Remember key and speed'),
                  const Text('So the next time a song (or a singer) starts where it was left.', style: TextStyle(color: Colors.white60, fontSize: 13)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (m, label) in [(KeyMemoryMode.off, 'Off'), (KeyMemoryMode.song, 'Per song'), (KeyMemoryMode.singer, 'Per singer')])
                        ChoiceChip(
                          key: Key('ps-keymem-${m.name}'),
                          label: Text(label),
                          selected: rules.keyMemory == m,
                          showCheckmark: false,
                          selectedColor: partyPink,
                          onSelected: (_) {
                            rules.keyMemory = m;
                            rules.changed();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            stepper(
              label: 'Show songs when idle',
              help: 'On the select screen, after this long with nothing typed, a list of songs shows.',
              value: rules.suggestAfter == 0 ? 'Never' : '${rules.suggestAfter} s',
              minus: const Key('ps-suggest-minus'),
              plus: const Key('ps-suggest-plus'),
              valueKey: const Key('ps-suggest-value'),
              onMinus: () {
                final i = PartyRules.suggestTimes.indexOf(rules.suggestAfter);
                rules.suggestAfter = PartyRules.suggestTimes[i <= 0 ? 0 : i - 1];
                rules.changed();
              },
              onPlus: () {
                final i = PartyRules.suggestTimes.indexOf(rules.suggestAfter);
                rules.suggestAfter = PartyRules.suggestTimes[i < 0 ? 0 : (i >= PartyRules.suggestTimes.length - 1 ? i : i + 1)];
                rules.changed();
              },
            ),
            toggle(const Key('ps-suggest-recent'), 'Idle list: recently played', 'The songs sung lately (random ones before any was sung). Off: always random songs.', rules.suggestRecent, (v) => rules.suggestRecent = v),
            toggle(const Key('ps-remove'), 'Guests can remove their songs', 'A guest can take their own waiting songs out.', rules.guestsRemove, (v) => rules.guestsRemove = v),
            stepper(
              label: 'Hide the buttons',
              help: 'After this long without a touch. A tap on the screen shows them again.',
              value: rules.hideButtons == 0 ? 'Never' : '${rules.hideButtons} s',
              minus: const Key('ps-hide-minus'),
              plus: const Key('ps-hide-plus'),
              valueKey: const Key('ps-hide-value'),
              onMinus: () {
                final i = PartyRules.hideTimes.indexOf(rules.hideButtons);
                rules.hideButtons = PartyRules.hideTimes[i <= 0 ? 0 : i - 1];
                rules.changed();
              },
              onPlus: () {
                final i = PartyRules.hideTimes.indexOf(rules.hideButtons);
                rules.hideButtons = PartyRules.hideTimes[i < 0 ? 0 : (i >= PartyRules.hideTimes.length - 1 ? i : i + 1)];
                rules.changed();
              },
            ),
            stepper(
              label: 'Guest page port',
              help: 'The number after the address in the invite. Applies the next time the party starts; a busy one is skipped.',
              value: '${rules.port}',
              minus: const Key('ps-port-minus'),
              plus: const Key('ps-port-plus'),
              valueKey: const Key('ps-port-value'),
              onMinus: () {
                final i = PartyRules.ports.indexOf(rules.port);
                rules.port = PartyRules.ports[i <= 0 ? 0 : i - 1];
                rules.changed();
              },
              onPlus: () {
                final i = PartyRules.ports.indexOf(rules.port);
                rules.port = PartyRules.ports[i < 0 ? 0 : (i >= PartyRules.ports.length - 1 ? i : i + 1)];
                rules.changed();
              },
            ),
            const SizedBox(height: 8),
            const Text('Background videos', style: TextStyle(color: partyPink, fontWeight: FontWeight.w800, letterSpacing: 1)),
            toggle(const Key('ps-bgv'), 'Rotate the BGV', 'The videos in RemoteTunes/BGV take turns behind the words.', rules.bgvRotate, (v) => rules.bgvRotate = v),
            if (rules.bgvRotate)
              stepper(
                label: 'Change',
                help: 'How long a video stays.',
                value: rules.bgvEvery == 0 ? 'Each song' : (rules.bgvEvery < 60 ? '${rules.bgvEvery} s' : '${rules.bgvEvery ~/ 60} min'),
                minus: const Key('ps-bgv-minus'),
                plus: const Key('ps-bgv-plus'),
                valueKey: const Key('ps-bgv-value'),
                onMinus: () {
                  final i = PartyRules.bgvTimes.indexOf(rules.bgvEvery);
                  rules.bgvEvery = PartyRules.bgvTimes[i <= 0 ? 0 : i - 1];
                  rules.changed();
                },
                onPlus: () {
                  final i = PartyRules.bgvTimes.indexOf(rules.bgvEvery);
                  rules.bgvEvery = PartyRules.bgvTimes[i < 0 ? 0 : (i >= PartyRules.bgvTimes.length - 1 ? i : i + 1)];
                  rules.changed();
                },
              ),
            const SizedBox(height: 8),
            const Text('Scoring', style: TextStyle(color: partyPink, fontWeight: FontWeight.w800, letterSpacing: 1)),
            toggle(const Key('ps-scoring'), 'Score the songs', 'Guests who are not singing give a score from 0 to 100.', rules.scoring, (v) => rules.scoring = v),
            toggle(const Key('ps-auto'), 'Auto score when no one votes', 'Otherwise no score is shown.', rules.autoScore, (v) => rules.autoScore = v),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// The song keypad
// ---------------------------------------------------------------------------------------------------------------------

class PartyKeypadPanel extends StatelessWidget {
  const PartyKeypadPanel({
    super.key,
    required this.keyText,
    required this.tempoText,
    required this.onKey,
    required this.onTempo,
    required this.onDigit,
    required this.onDelete,
    required this.onClear,
    required this.onReserve,
    required this.onFirst,
    required this.onList,
    required this.onBackground,
    required this.onPlay,
    required this.onStop,
    required this.playing,
    this.canTune = false,
    this.listCount = 0,
  });

  final String keyText;
  final String tempoText;
  final bool canTune;
  final void Function(int delta) onKey;
  final void Function(int delta) onTempo;
  final void Function(String digit) onDigit;
  final VoidCallback onDelete;
  final VoidCallback onClear;
  final VoidCallback onReserve;

  /// Null: FIRST is locked (the settings do not allow it).
  final VoidCallback? onFirst;
  final VoidCallback onList;
  final VoidCallback onBackground;
  final VoidCallback onPlay;
  final VoidCallback onStop;

  /// A song is being sung: the button reads PAUSE.
  final bool playing;
  final int listCount;

  @override
  Widget build(BuildContext context) {
    Widget key({required Key k, required Widget child, VoidCallback? onTap, VoidCallback? onLong, Color color = partyKey}) => Padding(
          padding: const EdgeInsets.all(3),
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(key: k, borderRadius: BorderRadius.circular(14), onTap: onTap, onLongPress: onLong, child: Center(child: child)),
          ),
        );
    Widget label(String text, {IconData? icon, Color? iconColor}) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: iconColor ?? Colors.white), const SizedBox(width: 6)],
            Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Colors.white)),
          ]),
        );
    Widget digit(String d) => key(k: Key('pk-$d'), onTap: () => onDigit(d), child: FittedBox(fit: BoxFit.scaleDown, child: Text(d, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w500, color: Colors.white))));
    Widget stepper(String name, String value, Key minusKey, Key plusKey, Key valueKey, void Function(int) on) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Material(
              color: partyKey,
              borderRadius: BorderRadius.circular(14),
              child: Row(
                children: [
                  IconButton(key: minusKey, padding: EdgeInsets.zero, constraints: const BoxConstraints.tightFor(width: 34, height: 34), icon: const Icon(Icons.remove_rounded), onPressed: canTune ? () => on(-1) : null),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(name, style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Colors.white60)),
                        Text(value, key: valueKey, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                  IconButton(key: plusKey, padding: EdgeInsets.zero, constraints: const BoxConstraints.tightFor(width: 34, height: 34), icon: const Icon(Icons.add_rounded), onPressed: canTune ? () => on(1) : null),
                ],
              ),
            ),
          ),
        );
    Widget row(List<Widget> cells) => Expanded(child: Row(children: [for (final c in cells) Expanded(child: c)]));
    return Theme(
      data: partyTheme(context),
      child: Material(
        color: partyPanel,
        child: SafeArea(
          left: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
                  child: Row(children: const [
                    Icon(Icons.dialpad_rounded, color: partyPink, size: 20),
                    SizedBox(width: 12),
                    Text('SONG KEYPAD', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 2)),
                  ]),
                ),
                Expanded(child: Row(children: [stepper('KEY', keyText, const Key('pk-key-minus'), const Key('pk-key-plus'), const Key('pk-key'), onKey), stepper('TEMPO', tempoText, const Key('pk-tempo-minus'), const Key('pk-tempo-plus'), const Key('pk-tempo'), onTempo)])),
                row([digit('1'), digit('2'), digit('3')]),
                row([digit('4'), digit('5'), digit('6')]),
                row([digit('7'), digit('8'), digit('9')]),
                row([
                  key(k: const Key('pk-del'), onTap: onDelete, onLong: onClear, child: label('DEL', icon: Icons.backspace_outlined)),
                  digit('0'),
                  key(k: const Key('pk-res'), onTap: onReserve, color: const Color(0xFF2E8B3E), child: label('RES', icon: Icons.playlist_add_rounded)),
                ]),
                row([
                  key(k: const Key('pk-first'), onTap: onFirst, color: const Color(0xFF8A5A12), child: label('FIRST', icon: onFirst == null ? Icons.lock_rounded : Icons.vertical_align_top_rounded)),
                  key(k: const Key('pk-list'), onTap: onList, color: const Color(0xFF7B4FD1), child: label(listCount > 0 ? 'LIST $listCount' : 'LIST', icon: Icons.queue_music_rounded)),
                  key(k: const Key('pk-bgv'), onTap: onBackground, color: const Color(0xFF7B4FD1), child: label('BGV', icon: Icons.photo_library_outlined)),
                ]),
                Expanded(
                  child: Row(children: [
                    Expanded(flex: 5, child: key(k: const Key('pk-play'), onTap: onPlay, color: const Color(0xFF1976D2), child: label(playing ? 'PAUSE' : 'PLAY', icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded))),
                    Expanded(flex: 5, child: key(k: const Key('pk-stop'), onTap: onStop, color: const Color(0xFFD32F2F), child: label('STOP', icon: Icons.stop_rounded))),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// The invitation
// ---------------------------------------------------------------------------------------------------------------------

class PartyJoinPanel extends StatefulWidget {
  const PartyJoinPanel({super.key, required this.server, required this.hostName, this.port = 8080});

  final PartyServer server;
  final String hostName;

  /// The port wanted first (a test asks for any).
  final int port;

  @override
  State<PartyJoinPanel> createState() => _PartyJoinPanelState();
}

class _PartyJoinPanelState extends State<PartyJoinPanel> {
  late final Future<List<String>> _urls = () async {
    await widget.server.start(wanted: widget.port);
    return widget.server.urls();
  }();

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: partyTheme(context),
      child: Material(
        color: partyPanel,
        child: SafeArea(
          left: false,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<List<String>>(
                future: _urls,
                builder: (context, snap) {
                  if (snap.hasError) return const Text('The party could not start.', key: Key('party-error'));
                  if (!snap.hasData) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
                  final urls = snap.data!;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('JOIN KARAOKE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 2)),
                      Text('Hosted by ${widget.hostName}', style: const TextStyle(fontSize: 15, color: Colors.white70)),
                      const SizedBox(height: 10),
                      if (urls.isEmpty)
                        const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Text('This phone is not on a Wi-Fi network, so guests cannot reach it.', key: Key('party-no-network'), textAlign: TextAlign.center))
                      else
                        Container(
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                          padding: const EdgeInsets.all(10),
                          child: QrImageView(key: const Key('party-qr'), data: urls.first, size: 170, padding: EdgeInsets.zero),
                        ),
                      const SizedBox(height: 8),
                      Text(widget.server.room, key: const Key('party-room'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 5, color: partyPink)),
                      const Text('Using existing Wi-Fi', style: TextStyle(color: Colors.white54)),
                      const Text('Scan to join and pick your song', textAlign: TextAlign.center, style: TextStyle(fontSize: 15)),
                      for (final u in urls) SelectableText(u, key: const Key('party-url'), style: const TextStyle(fontSize: 11, color: Colors.white38)),
                      ValueListenableBuilder<int>(
                        valueListenable: widget.server.guestCount,
                        builder: (_, n, __) => Padding(padding: const EdgeInsets.only(top: 4), child: Text('$n connected', key: const Key('party-count'), style: const TextStyle(color: Colors.white54))),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
