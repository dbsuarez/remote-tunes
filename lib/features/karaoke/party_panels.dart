/// The panels of the karaoke party stage: the host panel (queue and songs), the song keypad, the invitation with the QR code,
/// and the pages for the singers and the settings. Dark, with a pink accent, to sit beside the stage picture.
library;

import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'direct_connect.dart';
import 'karaoke_playlists.dart';
import 'karaoke_reservations.dart';
import 'machine_numbers.dart';
import 'duet.dart';
import 'melody_memory.dart' show melodyLevelLabel;
import 'party_rules.dart';
import 'party_server.dart';
import 'party_settings.dart';
import 'party_shared.dart';
import 'song_reports.dart';

const partyPink = Color(0xFFE5195E);
const partyPanel = Color(0xFF1B1B20);
const partyKey = Color(0xFF303036);

/// Dark colours with the pink accent, for what sits in a panel (so text fields, switches and tabs match).
ThemeData partyTheme(BuildContext context) {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: AppTheme.appFont);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: partyPink, secondary: partyPink, surface: partyPanel),
    scaffoldBackgroundColor: partyPanel,
    dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF1F1F25)),
    tabBarTheme: const TabBarThemeData(indicatorColor: partyPink, labelColor: partyPink, unselectedLabelColor: Colors.white60),
  );
}

String padNumber(int n) => n == 0 ? 'YouTube' : n.toString().padLeft(6, '0');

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
    this.beforeSettings,
    this.onSounds,
    this.onLook,
    this.onReport,
    this.onTv,
    this.tvName,
    this.onLists,
    this.shared,
    this.onRemote,
    this.onYoutube,
  });

  /// Opens the YouTube songs (null: not offered).
  final VoidCallback? onYoutube;

  /// Shows the link for the host's page on a second phone (null: not offered).
  final VoidCallback? onRemote;

  /// Opens the playlists to drop one into the queue (null: not offered).
  final VoidCallback? onLists;

  /// The lists guests gave: how many wait shows on that button.
  final PartyShared? shared;

  /// Connects to a TV, or puts the sound back on this phone (null: not offered). [tvName] is the TV that is connected.
  final VoidCallback? onTv;
  final String? tvName;

  /// The host says the song being sung is wrong (the reason); null: not offered.
  final void Function(String reason)? onReport;

  /// Opens the choice of sounds (null: not offered).
  final VoidCallback? onSounds;

  /// The words' effect was changed in the settings (the stage reads it again).
  final VoidCallback? onLook;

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

  /// Asked before the settings open (the admin's Karaoke only asks for the password); false: they stay shut.
  final Future<bool> Function()? beforeSettings;

  @override
  State<PartyHostPanel> createState() => _PartyHostPanelState();
}

class _PartyHostPanelState extends State<PartyHostPanel> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  _Sort _sort = _Sort.number;
  String _words = '';
  List<PartySong> _shown = const [];
  final Map<(_Sort, bool), List<PartySong>> _sorted = {};

  /// The songs show (and sort by) another machine's numbers while the keypads take them.
  bool get _machine => widget.rules.machineNumbers && MachineNumbers.current != null;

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

  List<PartySong> _inOrder(_Sort sort) => _sorted.putIfAbsent((sort, _machine), () {
        final list = [...widget.songs];
        switch (sort) {
          case _Sort.number when _machine:
            // Their numbers first, in order; the songs that have none after them, by ours.
            int theirs(PartySong s) {
              final t = MachineNumbers.current!.theirsOf(s.number);
              return t.isEmpty ? 1 << 40 : t.first;
            }
            list.sort((a, b) {
              final c = theirs(a).compareTo(theirs(b));
              return c != 0 ? c : a.number.compareTo(b.number);
            });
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
    _shown = words.isEmpty ? all : [for (final s in all) if (words.every('${s.title} ${s.artist} ${padNumber(s.number)} ${s.number} ${MachineNumbers.current?.labelOf(s.number) ?? ''}'.toLowerCase().contains)) s];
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
                    const Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('HOST PANEL', maxLines: 1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1.5)))),
                    if (widget.onRemote != null) IconButton(key: const Key('hp-remote'), tooltip: 'Host remote (second phone)', icon: const Icon(Icons.settings_remote_rounded), onPressed: widget.onRemote),
                    if (widget.onLists != null) IconButton(key: const Key('hp-lists'), tooltip: 'Playlists', icon: _listsIcon(), onPressed: widget.onLists),
                    if (widget.onTv != null)
                      IconButton(key: const Key('hp-tv'), tooltip: widget.tvName == null ? 'Sing on a TV' : 'On ${widget.tvName}: tap to sing on this phone again', icon: Icon(widget.tvName == null ? Icons.cast_rounded : Icons.cast_connected_rounded, color: widget.tvName == null ? null : partyPink), onPressed: widget.onTv),
                    IconButton(key: const Key('hp-singers'), tooltip: 'Singers', icon: const Icon(Icons.people_outline_rounded), onPressed: () => showSingers(context, widget.rules)),
                    IconButton(key: const Key('hp-settings'), tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: () async {
                      if (widget.beforeSettings != null && !await widget.beforeSettings!()) return;
                      if (context.mounted) await showPartySettings(context, widget.rules, onSounds: widget.onSounds, onLook: widget.onLook);
                    }),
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

  Widget _listsIcon() {
    const icon = Icon(Icons.queue_music_rounded);
    final shared = widget.shared;
    if (shared == null) return icon;
    return ListenableBuilder(
      listenable: shared,
      builder: (_, __) => Badge(isLabelVisible: shared.gifts.isNotEmpty, backgroundColor: partyPink, label: Text('${shared.gifts.length}', key: const Key('hp-gifts')), child: icon),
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
                        final by = widget.reservations.whoOf(path, widget.rules.hostName);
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
                              IconButton(
                                key: ValueKey('hp-duet-$i'),
                                tooltip: 'Duet',
                                icon: Icon(widget.reservations.partnerOf(path) == null ? Icons.person_add_alt_rounded : Icons.people_alt_rounded, size: 20),
                                onPressed: () async {
                                  final res = widget.reservations;
                                  final partner = await askDuetPartner(context, current: res.partnerOf(path), known: [for (final n in widget.rules.singers.keys) if (n != (res.singerOf(path) ?? widget.rules.hostName)) n]);
                                  if (partner != null) res.setPartner(path, partner);
                                },
                              ),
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
        Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 4), child: Row(children: [chip(_Sort.number, 'No.'), chip(_Sort.title, 'Title'), chip(_Sort.artist, 'Artist'), if (widget.onYoutube != null) Expanded(child: Align(alignment: Alignment.centerRight, child: IconButton(key: const Key('hp-youtube'), tooltip: 'YouTube songs', icon: const Icon(Icons.smart_display_rounded, color: Color(0xFFFF4040)), onPressed: widget.onYoutube)))])),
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
                        child: Text(shownNumber(s.number, machine: _machine), style: const TextStyle(color: partyPink, fontWeight: FontWeight.w800, fontSize: 15)),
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
  PartyShared? shared,
  Future<String> Function(SharedList list)? onTake,
  Random? random,
}) async {
  await playlists.load();
  if (!context.mounted) return;
  var said = '';
  String? ordering;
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
                if (shared != null && onTake != null)
                  GuestGifts(
                    shared: shared,
                    onTake: (l) async {
                      final text = await onTake(l);
                      if (ctx.mounted) setState(() => said = text);
                      return text;
                    },
                  ),
                if (said.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(said, key: const Key('pl-said'), style: const TextStyle(color: partyPink))),
                if (playlists.lists.isEmpty) const Text('No playlists yet. Save the waiting songs as one, or make one in the song list.', key: Key('pl-empty')),
                for (final l in playlists.lists) ...[
                  ListTile(
                    key: ValueKey('pl-${l.id}'),
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${l.songs.length} song${l.songs.length == 1 ? '' : 's'}${l.songs.isEmpty ? '' : ' • ${labelOf(l.songs.first)}…'}'),
                    trailing: Icon(ordering == l.id ? Icons.expand_less_rounded : Icons.playlist_add_rounded),
                    // A tap asks in which order the songs go in.
                    onTap: () => setState(() => ordering = ordering == l.id ? null : l.id),
                  ),
                  if (ordering == l.id)
                    Padding(
                      padding: const EdgeInsets.only(left: 16, bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final (order, label, icon) in const [
                            (AddOrder.listed, 'As listed', Icons.format_list_numbered_rounded),
                            (AddOrder.shuffle, 'Shuffle', Icons.shuffle_rounded),
                            (AddOrder.az, 'A–Z', Icons.sort_by_alpha_rounded),
                          ])
                            ActionChip(
                              key: ValueKey('pl-${l.id}-${order.name}'),
                              avatar: Icon(icon, size: 18),
                              label: Text(label),
                              onPressed: () {
                                onAdd(inAddOrder(l.songs, order, labelOf, random));
                                Navigator.pop(ctx);
                              },
                            ),
                        ],
                      ),
                    ),
                ],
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
    this.melody,
    this.onMelody,
    this.onMelodyChoose,
  });

  /// How loud the guide melody of the song being sung is (0 to 100 %), or null (no song with a melody found).
  final int? melody;

  /// The melody one step louder (100 goes to 0); a long press chooses which instrument it is.
  final VoidCallback? onMelody;
  final VoidCallback? onMelodyChoose;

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
            child: InkWell(key: k, borderRadius: BorderRadius.circular(14), onTap: onTap, onLongPress: onLong, child: Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: child))),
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
    // No wider than they look, so both names between them have room.
    final small = IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap);
    Widget stepper(String name, String value, Key minusKey, Key plusKey, Key valueKey, void Function(int) on) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Material(
              color: partyKey,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              // The buttons take the whole height of the key: easy to hit with a thumb mid-song.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IconButton(key: minusKey, padding: EdgeInsets.zero, style: small, constraints: const BoxConstraints(minWidth: 40, maxWidth: 40, minHeight: 34), icon: const Icon(Icons.remove_rounded), onPressed: canTune ? () => on(-1) : null),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(name, style: const TextStyle(fontSize: 10, letterSpacing: 0.8, color: Colors.white60)))),
                        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, key: valueKey, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)))),
                      ],
                    ),
                  ),
                  IconButton(key: plusKey, padding: EdgeInsets.zero, style: small, constraints: const BoxConstraints(minWidth: 40, maxWidth: 40, minHeight: 34), icon: const Icon(Icons.add_rounded), onPressed: canTune ? () => on(1) : null),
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
                Expanded(
                  child: Row(children: [
                    stepper('KEY', keyText, const Key('pk-key-minus'), const Key('pk-key-plus'), const Key('pk-key'), onKey),
                    stepper('TEMPO', tempoText, const Key('pk-tempo-minus'), const Key('pk-tempo-plus'), const Key('pk-tempo'), onTempo),
                    // The guide melody: each tap one step louder, 0 to 100 % (0: the singer carries the tune); hold to choose its instrument.
                    SizedBox(
                      width: 76,
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Material(
                          color: melody == 0 ? const Color(0xFF8A5A12) : partyKey,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            key: const Key('pk-melody'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: melody == null ? null : onMelody,
                            onLongPress: canTune ? onMelodyChoose : null,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('MELODY', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: Colors.white60)))),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      melody == null ? '–' : melodyLevelLabel(melody!),
                                      key: const Key('pk-melody-value'),
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: melody == null ? Colors.white38 : Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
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
  const PartyJoinPanel({super.key, required this.server, required this.hostName, this.name = PartyRules.partyDefault, this.locked = false, this.port = 8080});

  /// Nobody new can join.
  final bool locked;

  final PartyServer server;
  final String hostName;

  /// What the party is called.
  final String name;

  /// The port wanted first (a test asks for any).
  final int port;

  @override
  State<PartyJoinPanel> createState() => _PartyJoinPanelState();
}

class _PartyJoinPanelState extends State<PartyJoinPanel> {
  late final Future<bool> _running = () async {
    await widget.server.start(wanted: widget.port);
    return true;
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
              child: FutureBuilder<bool>(
                future: _running,
                builder: (context, snap) {
                  if (snap.hasError) return const Text('The party could not start.', key: Key('party-error'));
                  if (!snap.hasData) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(child: FittedBox(child: Text('JOIN ${widget.name.toUpperCase()}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 2)))),
                          const DirectConnectButton(),
                        ],
                      ),
                      Text('Hosted by ${widget.hostName}', style: const TextStyle(fontSize: 15, color: Colors.white70)),
                      const SizedBox(height: 10),
                      JoinCodes(server: widget.server, size: 150),
                      const SizedBox(height: 8),
                      JoinWord(server: widget.server, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 5, color: partyPink)),
                      if (widget.locked) const Text('The room is locked: no new guests', key: Key('party-locked'), style: TextStyle(color: Color(0xFFFFC107), fontWeight: FontWeight.w700)),
                      ValueListenableBuilder<int>(
                        valueListenable: widget.server.guestCount,
                        builder: (_, n, __) => Padding(padding: const EdgeInsets.only(top: 4), child: Text('$n connected', key: const Key('party-count'), style: const TextStyle(color: Colors.white54))),
                      ),
                      const DirectConnectTile(),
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
