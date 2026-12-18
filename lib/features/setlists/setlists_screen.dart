/// The Setlists screen (in the menu): pick a kind, and the app makes an ordered list from the songs it knows. The list can be
/// made again, reordered (drag), cut (swipe), played, or saved as a playlist; a Karaoke Night opens a party with its songs
/// waiting, or is saved as a karaoke playlist. The last list of each kind is kept on the phone.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/haptics.dart';
import '../../core/screen_awake.dart';
import '../library/import_actions.dart' show ProgressDialog;
import '../library/import_service.dart' show ImportProgress;
import '../../providers/connection_providers.dart' show playerCoreProvider;
import '../../providers/providers.dart';
import '../karaoke/karaoke_playlists.dart';
import '../karaoke/party_history.dart';
import '../music/local_music_source.dart';
import 'setlist_maker.dart';
import 'song_traits.dart';
import 'setlist_sources.dart';

/// What the screen does with the world (a test gives its own).
class SetlistActions {
  const SetlistActions({required this.librarySongs, required this.karaokeSongs, required this.play, required this.savePlaylist, required this.saveKaraokeList, this.karaokeAll, this.mark});

  /// Every karaoke song, with whether it is a duet or birit (for those two lists; null: [karaokeSongs]). [progress]: how many have
  /// been looked at, of how many (the first time each song is read).
  /// [stopped]: Stop was tapped (the songs read so far are used).
  final Future<List<SetlistSong>> Function(void Function(int done, int of) progress, bool Function() stopped)? karaokeAll;

  /// The owner says a song is not a duet (or not birit): it is kept so.
  final Future<void> Function(String path, {required bool birit})? mark;

  final Future<List<SetlistSong>> Function() librarySongs;
  final Future<List<SetlistSong>> Function() karaokeSongs;

  /// Plays the library songs of these ids, in this order.
  final Future<void> Function(List<int> ids) play;

  /// Saves a playlist of the library; says what happened.
  final Future<String> Function(String name, List<int> ids) savePlaylist;

  /// Saves a karaoke playlist; says what happened.
  final Future<String> Function(String name, List<String> paths) saveKaraokeList;
}

/// The last list of each kind, kept on the phone (the songs' keys).
class SetlistStore {
  static String _key(SetlistKind kind) => 'setlist_${kind.name}';

  static Future<List<Object>?> load(SetlistKind kind) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(kind));
      if (raw == null) return null;
      return [for (final k in jsonDecode(raw) as List) if (k is int || k is String) k as Object];
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(SetlistKind kind, List<SetlistSong> songs) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key(kind), jsonEncode([for (final s in songs) s.key]));
    } catch (_) {}
  }
}

class SetlistsScreen extends ConsumerStatefulWidget {
  const SetlistsScreen({super.key, this.actions, this.random, this.startParty, this.karaoke});

  /// The karaoke setlists (in Karaoke's menu) or the music ones (in Playlists); null: all of them.
  final bool? karaoke;

  final SetlistActions? actions;

  /// Opens a karaoke party with these songs waiting (null: not offered).
  final Future<void> Function(List<String> paths)? startParty;
  final Random? random;

  @override
  ConsumerState<SetlistsScreen> createState() => _SetlistsScreenState();
}

class _SetlistsScreenState extends ConsumerState<SetlistsScreen> {
  late final Random _random = widget.random ?? Random();
  late final SetlistActions _actions = widget.actions ?? _realActions();
  late final List<SetlistKind> _kinds = widget.karaoke == null ? SetlistKind.values : SetlistKind.of(karaoke: widget.karaoke!);
  late SetlistKind _kind = _kinds.first;

  /// The songs to choose from, read once each.
  Future<List<SetlistSong>>? _library, _karaoke, _all;

  /// How many karaoke songs have been looked at, of how many (while the Duets or Birit list is first made), in the progress card.
  final _looked = ValueNotifier<ImportProgress?>(null);
  bool _card = false, _stopLooking = false;

  /// The first look at the songs: the progress card shows (only when songs are really read), Stop ends it.
  void _onLooked(int done, int of) {
    _looked.value = ImportProgress(done, of, 'Each song once: next time it opens at once.');
    if (_card || done >= of || !mounted) return;
    _card = true;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: ProgressDialog(key: const Key('setlist-looking'), progress: _looked, title: 'Looking at the karaoke songs', onStop: () => _stopLooking = true),
      ),
    ));
  }

  void _closeCard() {
    if (!_card || !mounted) return;
    _card = false;
    Navigator.of(context).pop();
  }

  static bool _traitKind(SetlistKind k) => k == SetlistKind.duets || k == SetlistKind.birit;
  final Map<SetlistKind, List<SetlistSong>> _lists = {};
  bool _busy = false;
  String? _problem;

  SetlistActions _realActions() => SetlistActions(
        librarySongs: () => librarySetlistSongs(ref.read(databaseProvider)),
        karaokeSongs: () async {
          final history = PartyHistory();
          await history.load();
          final lists = KaraokePlaylists();
          return karaokeSetlistSongs(songs: await karaokeSongs(), sung: history.all, inPlaylists: await karaokePlaylistSongs(lists), random: _random, store: await TraitStore.mine());
        },
        karaokeAll: (progress, stopped) async {
          final history = PartyHistory();
          await history.load();
          final lists = KaraokePlaylists();
          return karaokeAllSetlistSongs(
            songs: await karaokeSongs(),
            sung: history.all,
            inPlaylists: await karaokePlaylistSongs(lists),
            store: await TraitStore.mine(),
            marks: await SongMarks.load(),
            progress: progress,
            stopped: stopped,
          );
        },
        mark: (path, {required birit}) async => (await SongMarks.load()).mark(path, birit: birit, yes: false),
        play: (ids) async {
          final core = await ref.read(playerCoreProvider.future);
          await LocalMusicSource(core.library, core.engine).playSongs(ids);
        },
        savePlaylist: (name, ids) async {
          final library = (await ref.read(playerCoreProvider.future)).library;
          final id = await library.createPlaylist(name);
          await library.addToPlaylist(id, ids);
          return 'Saved the playlist "$name" (${ids.length} songs).';
        },
        saveKaraokeList: (name, paths) async {
          final lists = KaraokePlaylists();
          await lists.load();
          final made = await lists.create(name, paths);
          return made == null
              ? 'No more karaoke playlists can be made (${KaraokePlaylists.mostLists} at most).'
              : 'Saved the karaoke playlist "$name". In the party: Playlists, then Add all.';
        },
      );

  @override
  void initState() {
    super.initState();
    unawaited(_show(_kind));
  }

  Future<List<SetlistSong>> _songsFor(SetlistKind kind) {
    if (_traitKind(kind)) {
      final all = _actions.karaokeAll;
      if (all == null) return _all ??= _actions.karaokeSongs();
      // The screen stays on while every song is read the first time.
      return _all ??= () async {
        _stopLooking = false;
        try {
          return await ScreenAwake.during(() => all(_onLooked, () => _stopLooking));
        } finally {
          _closeCard();
        }
      }();
    }
    return kind.karaoke ? (_karaoke ??= _actions.karaokeSongs()) : (_library ??= _actions.librarySongs());
  }

  @override
  void dispose() {
    _looked.dispose();
    super.dispose();
  }

  /// Hold a song of Duets or Birit: "Not a duet" / "Not birit" takes it out, and it stays out.
  Future<void> _notThis(int index) async {
    final kind = _kind;
    if (!_traitKind(kind)) return;
    final birit = kind == SetlistKind.birit;
    final song = _lists[kind]![index];
    final yes = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListTile(
          key: const Key('setlist-not-this'),
          leading: const Icon(Icons.remove_circle_outline_rounded),
          title: Text(birit ? 'Not birit' : 'Not a duet'),
          subtitle: Text('"${song.title}" is taken out of ${kind.label}, and kept out.'),
          onTap: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (yes != true || !mounted) return;
    await _actions.mark?.call(song.key as String, birit: birit);
    final all = await _all;
    if (all != null) {
      final at = all.indexWhere((s) => s.key == song.key);
      if (at >= 0) all[at] = birit ? all[at].marked(birit: false) : all[at].marked(duet: false);
    }
    if (!mounted) return;
    final list = _lists[kind]!;
    list.removeWhere((s) => s.key == song.key);
    _changed();
    _say('"${song.title}" is no longer in ${kind.label}.');
  }

  /// Shows the kept list of [kind], or makes one.
  Future<void> _show(SetlistKind kind) async {
    setState(() {
      _kind = kind;
      _problem = null;
    });
    if (_lists.containsKey(kind)) return;
    setState(() => _busy = true);
    try {
      final all = await _songsFor(kind);
      final kept = await SetlistStore.load(kind);
      final byKey = {for (final s in all) s.key: s};
      final again = [for (final k in kept ?? const <Object>[]) ?byKey[k]];
      _lists[kind] = again.isNotEmpty ? again : _make(kind, all);
      if (again.isEmpty) unawaited(SetlistStore.save(kind, _lists[kind]!));
    } catch (e) {
      _problem = kind.karaoke ? 'The karaoke songs could not be read.' : 'The library could not be read.';
    }
    if (mounted) setState(() => _busy = false);
  }

  List<SetlistSong> _make(SetlistKind kind, List<SetlistSong> all) => makeSetlist(kind, all, random: _random);

  Future<void> _regenerate() async {
    Haptics.fire(HapticKind.selection);
    final all = await _songsFor(_kind);
    if (!mounted) return;
    setState(() => _lists[_kind] = _make(_kind, all));
    unawaited(SetlistStore.save(_kind, _lists[_kind]!));
  }

  /// Reads the songs again and makes a new list.
  Future<void> _retry() async {
    if (_traitKind(_kind)) {
      _all = null;
    } else if (_kind.karaoke) {
      _karaoke = null;
    } else {
      _library = null;
    }
    _lists.remove(_kind);
    await _show(_kind);
  }

  void _changed() {
    setState(() {});
    unawaited(SetlistStore.save(_kind, _lists[_kind]!));
  }

  void _say(String text, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));

  void _remove(int index) {
    final list = _lists[_kind]!;
    final kind = _kind;
    final gone = list.removeAt(index);
    _changed();
    _say('Took out "${gone.title}".', action: SnackBarAction(label: 'UNDO', onPressed: () {
      if (!mounted) return;
      final l = _lists[kind]!;
      l.insert(index.clamp(0, l.length), gone);
      if (_kind == kind) {
        _changed();
      } else {
        unawaited(SetlistStore.save(kind, l));
      }
    }));
  }

  Future<void> _save() async {
    final list = _lists[_kind] ?? const [];
    if (list.isEmpty) return;
    final now = DateTime.now();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final name = await _askName('${_kind.label} ${now.day} ${months[now.month - 1]}');
    if (name == null || !mounted) return;
    try {
      final said = _kind.karaoke
          ? await _actions.saveKaraokeList(name, [for (final s in list) s.key as String])
          : await _actions.savePlaylist(name, [for (final s in list) s.key as int]);
      if (mounted) _say(said);
    } catch (_) {
      if (mounted) _say('The playlist could not be saved.');
    }
  }

  Future<String?> _askName(String suggested) {
    final controller = TextEditingController(text: suggested);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as a playlist'),
        content: TextField(key: const Key('setlist-name'), controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
          FilledButton(
            key: const Key('setlist-name-ok'),
            onPressed: () {
              final n = controller.text.trim();
              if (n.isNotEmpty) Navigator.pop(ctx, n);
            },
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
  }

  Future<void> _play() async {
    final list = _lists[_kind] ?? const [];
    if (list.isEmpty || _kind.karaoke) return;
    Haptics.fire(HapticKind.medium);
    try {
      await _actions.play([for (final s in list) s.key as int]);
      if (mounted) _say('Playing ${_kind.label} (${list.length} songs).');
    } catch (_) {
      if (mounted) _say('The songs could not be played.');
    }
  }

  static String _minutes(int seconds) {
    final m = (seconds / 60).round();
    return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
  }

  @override
  Widget build(BuildContext context) {
    final list = _lists[_kind];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.karaoke == false ? 'Make a list for me' : 'Setlists')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final k in _kinds)
                  ChoiceChip(key: Key('setlist-kind-${k.name}'), label: Text(k.label), selected: k == _kind, onSelected: (_) => unawaited(_show(k))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(_kind.help, style: theme.textTheme.bodySmall),
          ),
          if (list != null && list.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text('${_kind.label} · ${list.length} song${list.length == 1 ? '' : 's'} · ${_minutes(lengthOf(list))}', key: const Key('setlist-summary'), style: theme.textTheme.titleMedium),
            ),
          Expanded(child: _body(list)),
          if (list != null && list.isNotEmpty)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(child: OutlinedButton.icon(key: const Key('setlist-again'), onPressed: _busy ? null : _regenerate, icon: const Icon(Icons.refresh_rounded), label: const Text('Regenerate'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(key: const Key('setlist-save'), onPressed: _save, icon: const Icon(Icons.playlist_add_rounded), label: const Text('Save'))),
                    if (_kind.karaoke && widget.startParty != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('setlist-party'),
                          onPressed: () {
                            Haptics.fire(HapticKind.medium);
                            unawaited(widget.startParty!([for (final s in _lists[_kind]!) s.key as String]));
                          },
                          icon: const Icon(Icons.mic_external_on_rounded),
                          label: const Text('Party'),
                        ),
                      ),
                    ],
                    if (!_kind.karaoke) ...[
                      const SizedBox(width: 8),
                      Expanded(child: FilledButton.icon(key: const Key('setlist-play'), onPressed: _play, icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play'))),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(List<SetlistSong>? list) {
    if (_busy || (list == null && _problem == null)) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(_kind.karaoke ? 'Looking at the karaoke songs…' : 'Looking at the library…'),
        ]),
      );
    }
    if (_problem != null || list!.isEmpty) {
      final text = _problem ??
          switch (_kind) {
            SetlistKind.karaokeNight => 'No karaoke songs yet. Put them in RemoteTunes/MyKarMid, or add a song pack.',
            SetlistKind.warmUp => 'Nothing for a Warm Up yet: it takes songs you have played before. Play some music first.',
            SetlistKind.newToYou => 'Every song has been played lately. Add some new music.',
            SetlistKind.chill => 'No slow songs found. Genres such as Acoustic or Classical help.',
            SetlistKind.karaokeWarmUp => 'Nothing for a Warm Up yet: it takes songs sung at a party before, or in a karaoke playlist.',
            SetlistKind.slowSongs => 'No slow karaoke songs found.',
            SetlistKind.notSungYet => 'Every song has been sung lately.',
            SetlistKind.duets => 'No duets found. A song can be put in Duets from its menu in the songs list.',
            SetlistKind.birit => 'No birit songs found (they need a melody in the file). A song can be put in Birit from its menu in the songs list.',
          };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, key: const Key('setlist-empty'), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(key: const Key('setlist-retry'), onPressed: _retry, child: const Text('Try again')),
          ]),
        ),
      );
    }
    return ReorderableListView.builder(
      key: const Key('setlist-list'),
      buildDefaultDragHandles: false,
      itemCount: list.length,
      onReorder: (from, to) {
        if (to > from) to--;
        list.insert(to, list.removeAt(from));
        _changed();
      },
      itemBuilder: (context, i) {
        final s = list[i];
        return Dismissible(
          key: ValueKey('setlist-${s.key}'),
          direction: DismissDirection.endToStart,
          background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), color: Theme.of(context).colorScheme.errorContainer, child: const Icon(Icons.remove_circle_outline_rounded)),
          onDismissed: (_) => _remove(i),
          child: ListTile(
            key: Key('setlist-row-$i'),
            onLongPress: _traitKind(_kind) && _actions.mark != null ? () => unawaited(_notThis(i)) : null,
            leading: SizedBox(width: 32, child: Center(child: Text('${i + 1}', style: Theme.of(context).textTheme.titleSmall))),
            title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text([if (s.artist.isNotEmpty) s.artist, _energyName(s.energy)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle_rounded))),
          ),
        );
      },
    );
  }

  static String _energyName(Energy e) => switch (e) {
        Energy.slow => 'slow',
        Energy.mid => 'steady',
        Energy.lively => 'lively',
      };
}
