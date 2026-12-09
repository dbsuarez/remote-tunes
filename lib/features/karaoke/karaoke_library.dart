/// The karaoke songs: the `.mid` and `.kar` files of a folder the owner chose, with a search, and the choice of sounds.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/permissions.dart';
import '../../providers/library_providers.dart' show permissionsProvider;
import '../library/folder_browser.dart';
import 'karaoke_engine.dart';
import 'karaoke_player.dart';
import 'karaoke_keypad.dart';
import 'karaoke_playlist_ui.dart';
import 'karaoke_reservations.dart';
import '../tv/tv_display_screen.dart';
import '../tv/tv_picker.dart';
import 'karaoke_tags.dart';
import 'karaoke_playlists.dart';
import 'song_pack.dart';
import 'soundfont_store.dart';

/// Where the songs (and the song pack) are looked for when no folder was chosen: beside Downloads, Music and so on.
const defaultKaraokeFolder = '/storage/emulated/0/RemoteTunes/DATA';

const karaokeExtensions = {'mid', 'kar', 'midi'};

bool isKaraokeFile(String path) => karaokeExtensions.contains(p.extension(path).toLowerCase().replaceFirst('.', ''));

/// A file name as a song name: "Air_Supply_-_Here_I_am.mid" becomes "Air Supply - Here I am".
String songNameOf(String path) {
  if (isPackPath(path)) return SongPack.current?.byPath(path)?.label ?? path;
  return _fileSongName(path);
}

/// The line under a song in the lists: its folder, or for a song in the pack its number and artist (so a number can be searched).
String songSubtitleOf(String path) {
  if (isPackPath(path)) {
    final s = SongPack.current?.byPath(path);
    return s == null ? '' : '${s.number.toString().padLeft(6, '0')}${s.artist.isEmpty ? '' : ' · ${s.artist}'}';
  }
  return p.basename(p.dirname(path));
}

String _fileSongName(String path) => p.basenameWithoutExtension(path).replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

class KaraokeLibraryScreen extends ConsumerStatefulWidget {
  const KaraokeLibraryScreen({super.key, this.engine, this.store, this.beforePlaying});

  /// What plays (the phone's synthesizer; a test passes its own).
  final KaraokeEngine? engine;
  final SoundfontStore? store;

  /// Called when a song is opened: the music player is paused here.
  final Future<void> Function()? beforePlaying;

  @override
  ConsumerState<KaraokeLibraryScreen> createState() => _KaraokeLibraryScreenState();
}

class _KaraokeLibraryScreenState extends ConsumerState<KaraokeLibraryScreen> {
  static const _folderKey = 'karaoke_folder';
  late final KaraokeEngine _engine = widget.engine ?? MidiProEngine();
  late final SoundfontStore _store = widget.store ?? SoundfontStore();
  final _search = TextEditingController();
  final _playlists = KaraokePlaylists();

  /// The songs reserved on the keypad (kept while this screen is open).
  final _reservations = KaraokeReservations();

  /// The song last opened in the player (kept up to date as songs are changed there): marked in the lists.
  final _playing = ValueNotifier<String?>(null);

  /// 0: the songs; 1: the playlists.
  int _tab = 0;
  String _words = '';
  String? _folder;
  List<String> _songs = const [];
  bool _scanning = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _playlists.load();
    _load();
  }

  @override
  void dispose() {
    _playlists.dispose();
    _reservations.dispose();
    _playing.dispose();
    _search.dispose();
    unawaited(_engine.release());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var folder = prefs.getString(_folderKey);
      // Nothing chosen yet: the RemoteTunes/DATA folder at the root of the phone is used if it is there (also when the folder chosen before is gone).
      if ((folder == null || !Directory(folder).existsSync()) && Directory(defaultKaraokeFolder).existsSync()) {
        folder = defaultKaraokeFolder;
        await prefs.setString(_folderKey, folder);
      }
      if (folder != null) {
        _folder = folder;
        await _scan();
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _scan() async {
    final root = _folder;
    if (root == null) return;
    setState(() {
      _scanning = true;
      _message = null;
    });
    final source = ref.read(folderSourceProvider);
    final found = <String>[];
    SongPack? pack;
    String? packProblem;
    Future<void> walk(String folder, int depth) async {
      if (found.length >= 3000 || depth > 6) return;
      final contents = await source.list(folder);
      found.addAll(contents.files.where(isKaraokeFile));
      // A song pack (songs.rtidx beside songs.rtpack): all its songs, however many.
      final index = contents.files.where((f) => p.basename(f) == packIndexName).firstOrNull;
      if (index != null && pack == null) {
        try {
          pack = await SongPack.open(index);
        } on SongPackException catch (e) {
          packProblem = e.message;
        } catch (_) {
          packProblem = 'The song pack could not be read.';
        }
      }
      for (final sub in contents.folders) {
        await walk(sub, depth + 1);
      }
    }

    try {
      await walk(root, 0);
      final opened = pack;
      SongPack.current = opened;
      if (opened != null) found.addAll(opened.songs.map((s) => s.path));
      found.sort((a, b) => songNameOf(a).toLowerCase().compareTo(songNameOf(b).toLowerCase()));
      _songs = found;
      if (found.isEmpty) _message = packProblem ?? 'There are no .mid or .kar files in that folder.';
    } catch (_) {
      _message = 'That folder could not be read.';
    }
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _chooseFolder() async {
    final permissions = ref.read(permissionsProvider);
    if (await permissions.ensureMusicAccess() != PermissionOutcome.granted) {
      if (mounted) setState(() => _message = "To find songs, allow RemoteTunes to read music and audio in the phone's settings.");
      return;
    }
    if (!mounted) return;
    final folder = await showFolderBrowser(
      context,
      title: 'Choose the karaoke folder',
      action: 'Use this folder',
      showTypes: karaokeExtensions,
      needsAllFiles: true,
    );
    if (folder == null) return;
    _folder = folder;
    try {
      await (await SharedPreferences.getInstance()).setString(_folderKey, folder);
    } catch (_) {}
    await _scan();
  }

  /// The song a number on the keypad stands for: the pack's numbers.
  KeypadSong? _byNumber(int n) {
    final s = SongPack.current?.byNumber(n);
    return s == null ? null : KeypadSong(s.path, s.title, s.artist);
  }

  /// Plays [path]; with a [queue] (a playlist) the songs after it follow, one by one.
  Future<void> _open(String path, {List<String> queue = const []}) async {
    await widget.beforePlaying?.call();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => KaraokePlayerScreen(
        path: path,
        engine: _engine,
        store: _store,
        connectTv: connectToTv,
        songs: _songs,
        queue: queue,
        reservations: _reservations,
        onSong: (p) => _playing.value = p,
        pickFile: (extensions, title) => showFileBrowser(
          context,
          title: title,
          extensions: extensions,
          needsAllFiles: true,
          systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
        ),
      ),
    ));
  }

  Future<void> _sounds() async {
    final current = await _store.choice();
    final have = <SoundfontKind>{for (final f in downloadableFonts) if (await _store.hasFont(f)) f.kind};
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SoundsSheet(store: _store, current: current, have: have, engine: _engine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = _words.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shown = [for (final s in _songs) if (words.every((w) => '${songNameOf(s)} ${songSubtitleOf(s)}'.toLowerCase().contains(w))) s];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Karaoke'),
        actions: [
          IconButton(
            key: const Key('karaoke-tv-screen'),
            tooltip: 'Use this device as a TV screen',
            icon: const Icon(Icons.tv_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TvDisplayScreen(name: 'RemoteTunes (this phone)'))),
          ),
          IconButton(key: const Key('karaoke-sounds'), tooltip: 'Sounds', icon: const Icon(Icons.piano_rounded), onPressed: _sounds),
          IconButton(key: const Key('karaoke-folder'), tooltip: 'Choose the folder', icon: const Icon(Icons.folder_open_rounded), onPressed: _chooseFolder),
        ],
      ),
      body: _folder == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.mic_external_on_rounded, size: 56),
                    const SizedBox(height: 12),
                    const Text('Choose the folder with your .kar and .mid songs (or a song pack). The words in the files are shown as they are sung.\n\nTip: a folder named RemoteTunes/DATA at the root of the phone is found by itself.', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(key: const Key('karaoke-choose'), onPressed: _chooseFolder, icon: const Icon(Icons.folder_open_rounded), label: const Text('Choose the folder')),
                    if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!, textAlign: TextAlign.center)),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: SegmentedButton<int>(
                    key: const Key('karaoke-tabs'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, icon: Icon(Icons.music_note_rounded), label: Text('Songs')),
                      ButtonSegment(value: 1, icon: Icon(Icons.queue_music_rounded), label: Text('Playlists')),
                      ButtonSegment(value: 2, icon: Icon(Icons.dialpad_rounded), label: Text('Keypad')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (v) => setState(() => _tab = v.first),
                  ),
                ),
                if (_tab == 2)
                  Expanded(child: SongKeypad(reservations: _reservations, onPlay: (path) => _open(path), lookup: _byNumber))
                else if (_tab == 1)
                  Expanded(child: _playlistsTab(theme))
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: TextField(
                      key: const Key('karaoke-search'),
                      controller: _search,
                      decoration: InputDecoration(
                        hintText: 'Search ${_songs.length} songs',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                      ),
                      onChanged: (v) => setState(() => _words = v),
                    ),
                  ),
                  if (_scanning) const LinearProgressIndicator(),
                  if (_message != null) Padding(padding: const EdgeInsets.all(16), child: Text(_message!)),
                  Expanded(
                    child: ValueListenableBuilder<String?>(
                      valueListenable: _playing,
                      builder: (context, playing, _) => ListView.builder(
                      key: const Key('karaoke-list'),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final path = shown[i];
                        return ListTile(
                          key: ValueKey('karaoke-song-$path'),
                          selected: path == playing,
                          leading: Icon(path == playing ? Icons.graphic_eq_rounded : Icons.music_note_rounded),
                          title: Text(songNameOf(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(songSubtitleOf(path), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                          onTap: () => _open(path),
                          trailing: PopupMenuButton<String>(
                            key: ValueKey('karaoke-menu-$path'),
                            tooltip: 'More',
                            onSelected: (v) {
                              if (v == 'play') {
                                _open(path);
                              } else if (v == 'playlist') {
                                addSongsToKaraokePlaylist(context, _playlists, [path]);
                              } else if (v == 'reserve') {
                                final place = _reservations.reserve(path);
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(place == 0 ? 'Reserved already.' : 'Reserved (${place == 1 ? 'next' : 'number $place'}).')));
                              } else if (v == 'first') {
                                _reservations.reserveFirst(path);
                              } else if (v == 'tags') {
                                editKaraokeTags(context, path);
                              } else if (v == 'all') {
                                // Everything shown now, from this song on, one after the other.
                                _open(path, queue: shown);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'play', child: Text('Play')),
                              const PopupMenuItem(value: 'reserve', child: Text('Reserve (play after the others)')),
                              const PopupMenuItem(value: 'first', child: Text('Play next')),
                              const PopupMenuItem(value: 'playlist', child: Text('Add to a playlist')),
                              const PopupMenuItem(value: 'tags', child: Text('Edit title and artist')),
                              const PopupMenuItem(value: 'all', child: Text('Play this list from here')),
                            ],
                          ),
                        );
                      },
                    ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  /// The playlists: each opens its page; a button makes a new one.
  Widget _playlistsTab(ThemeData theme) => ListenableBuilder(
        listenable: _playlists,
        builder: (context, _) {
          final lists = _playlists.lists;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    FilledButton.icon(
                      key: const Key('karaoke-new-playlist'),
                      onPressed: () async {
                        final name = await askPlaylistName(context);
                        if (name != null) await _playlists.create(name);
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('New playlist'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: lists.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No playlists yet. Make one here, or use the ⋮ button of a song: Add to a playlist.', key: const Key('karaoke-no-playlists'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)))
                    : ListView.builder(
                        key: const Key('karaoke-playlists'),
                        itemCount: lists.length,
                        itemBuilder: (context, i) {
                          final l = lists[i];
                          return ListTile(
                            key: ValueKey('karaoke-playlist-${l.id}'),
                            leading: const Icon(Icons.queue_music_rounded),
                            title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${l.songs.length} song${l.songs.length == 1 ? '' : 's'}'),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => KaraokePlaylistScreen(
                                lists: _playlists,
                                id: l.id,
                                nameOf: songNameOf,
                                playing: _playing,
                                onPlay: (queue, start) => _open(queue[start], queue: queue),
                              ),
                            )),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      );
}

/// The choice of sounds: the one that comes with the app, the larger one to download, or a file of the owner's.
class _SoundsSheet extends StatefulWidget {
  const _SoundsSheet({required this.store, required this.current, required this.have, required this.engine});

  final SoundfontStore store;
  final SoundfontChoice current;
  final Set<SoundfontKind> have;
  final KaraokeEngine engine;

  @override
  State<_SoundsSheet> createState() => _SoundsSheetState();
}

class _SoundsSheetState extends State<_SoundsSheet> {
  late SoundfontChoice _choice = widget.current;
  late final Set<SoundfontKind> _have = {...widget.have};
  double? _done;
  bool _busy = false;
  String? _error;

  Future<void> _pick(SoundfontChoice c) async {
    await widget.store.choose(c);
    if (mounted) setState(() => _choice = c);
  }

  Future<void> _download(DownloadableFont font) async {
    setState(() {
      _busy = true;
      _error = null;
      _done = 0;
    });
    try {
      final c = await widget.store.downloadFont(font, (d) {
        if (mounted) setState(() => _done = d);
      });
      _have.add(font.kind);
      _choice = c;
    } on SoundfontException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _own() async {
    final path = await showFileBrowser(
      context,
      title: 'Choose a soundfont',
      extensions: const {'sf2', 'sf3'},
      needsAllFiles: true,
      systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
    );
    if (path == null) return;
    await _pick(SoundfontChoice(SoundfontKind.own, path));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget radio(SoundfontKind kind, String title, String subtitle, {Widget? trailing, VoidCallback? onTap}) => ListTile(
          key: Key('karaoke-sf-${kind.name}'),
          leading: Icon(_choice.kind == kind ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: trailing,
          onTap: onTap,
        );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Sounds for the songs', style: theme.textTheme.titleMedium)),
            radio(SoundfontKind.bundled, 'GeneralUser GS', 'Comes with the app, 32 MB.', onTap: () => _pick(SoundfontChoice.bundled)),
            for (final font in downloadableFonts)
              radio(
                font.kind,
                font.name,
                _have.contains(font.kind) ? 'Downloaded. ${font.blurb.split('. ').first}.' : font.blurb,
                trailing: _have.contains(font.kind)
                    ? IconButton(
                        key: Key('karaoke-sf-delete-${font.kind.name}'),
                        tooltip: 'Delete the download',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: _busy
                            ? null
                            : () async {
                                await widget.store.deleteFont(font);
                                _have.remove(font.kind);
                                _choice = await widget.store.choice();
                                if (mounted) setState(() {});
                              },
                      )
                    : FilledButton(key: Key('karaoke-sf-download-${font.kind.name}'), onPressed: _busy ? null : () => _download(font), child: const Text('Download')),
                onTap: _have.contains(font.kind) ? () async => _pick(SoundfontChoice(font.kind, (await widget.store.fontFile(font)).path)) : null,
              ),
            if (_busy) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: LinearProgressIndicator(key: const Key('karaoke-sf-progress'), value: _done)),
            if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
            // The soundfonts put in RemoteTunes/SF on the phone: listed by themselves.
            for (final (i, path) in soundfontsIn().indexed)
              ListTile(
                key: Key('karaoke-sf-file-$i'),
                leading: Icon(_choice.kind == SoundfontKind.own && _choice.path == path ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                title: Text(path.split(RegExp(r'[\\/]')).last, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: const Text('From the RemoteTunes/SF folder.'),
                onTap: () => _pick(SoundfontChoice(SoundfontKind.own, path)),
              ),
            radio(
              SoundfontKind.own,
              'Another file',
              _choice.kind == SoundfontKind.own && !soundfontsIn().contains(_choice.path) ? _choice.label : 'Choose an .sf2 or .sf3 file from anywhere.',
              onTap: _own,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text('The new sounds are used the next time a song is opened.', style: theme.textTheme.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}
