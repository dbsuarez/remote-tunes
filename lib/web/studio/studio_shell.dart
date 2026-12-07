/// The web studio: a library on the left, the songs in the middle, the song playing on the right and the controls along the
/// bottom, the panels with handles to drag. It works over a [PlaybackSession] and its [MusicSource], so it shows the other
/// phone's library now and can show the cloud's the same way.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/lyrics/lrc.dart';
import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import '../../core/protocol/protocol.dart';
import '../../core/session/playback_session.dart';
import '../../features/music/opens_at_playing.dart';
import 'panel_layout.dart';
import 'studio_library.dart';
import 'web_lyrics_stage.dart';
import '../../core/widgets/playback_widgets.dart';

/// Below this width the studio gives way to the narrow page.
const studioMinWidth = 960.0;

String _long(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h > 0) return '$h hr ${m.toString().padLeft(2, '0')} min';
  return '$m min';
}

class StudioShell extends StatefulWidget {
  const StudioShell({super.key, required this.session, this.sizes, this.actions = const [], this.brand = 'RemoteTunes', this.modeSwitch, this.canEditPlaylists = true, this.onEdit, this.onUpload});

  /// The player as it is now (the page builds a new one whenever it changes).
  final PlaybackSession session;

  /// The panel widths (a test passes its own).
  final StudioSizes? sizes;

  /// Buttons at the right of the top bar (cloud, disconnect...).
  final List<Widget> actions;
  final String brand;

  /// The switch between playing here and controlling the phone (null: none).
  final Widget? modeSwitch;

  /// Songs can be added to the playlists from the menu of a row (the cloud's playlists are changed in its own page).
  final bool canEditPlaylists;

  /// Changes a song's details and cover (null: songs cannot be edited here). It is given the song of the row.
  final Future<void> Function(RemoteSong song)? onEdit;

  /// Sends a song of this computer up to the cloud (offline files only).
  final Future<void> Function(RemoteSong song)? onUpload;

  @override
  State<StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<StudioShell> {
  late final StudioLibrary _library = StudioLibrary(widget.session.source)..load();
  StudioSizes? _sizes;
  final _search = TextEditingController();
  Timer? _typing;

  /// In a narrow window the three panels are pages: 0 library, 1 songs, 2 the song playing.
  int _page = 1;

  /// The player as it is now, for the full-screen lyrics that lie over this page.
  late final LiveSession _live = LiveSession(widget.session);

  /// The full-screen lyrics: only the words, over a background.
  void _fullScreenLyrics() {
    _live.update(widget.session);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WebLyricsStage(live: _live)));
  }

  PlaybackSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    if (widget.sizes != null) {
      _sizes = widget.sizes;
    } else {
      StudioSizes.load().then((s) {
        if (mounted) setState(() => _sizes = s);
      });
    }
  }

  @override
  void didUpdateWidget(StudioShell old) {
    super.didUpdateWidget(old);
    _library.source = widget.session.source;
    // After this frame: the full-screen lyrics may be asked to redraw by it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _live.update(widget.session);
    });
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _library.dispose();
    _live.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () => _library.search(text));
  }

  void _home() {
    _search.clear();
    _library.select(const StudioSelection.all());
  }

  /// The keys of a music player: space plays and pauses, the arrows seek and change the volume. Typing in a box is left alone.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return KeyEventResult.ignored;
    if (focus?.context?.widget is EditableText) return KeyEventResult.ignored;
    final p = session.state;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.space) {
      session.toggle();
    } else if (key == LogicalKeyboardKey.arrowRight) {
      shift ? session.next() : session.seek(p.positionSeconds + 5);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      shift ? session.previous() : session.seek((p.positionSeconds - 5).clamp(0, 1 << 30));
    } else if (key == LogicalKeyboardKey.arrowUp) {
      session.setVolume((p.volume + 0.05).clamp(0.0, 1.0));
    } else if (key == LogicalKeyboardKey.arrowDown) {
      session.setVolume((p.volume - 0.05).clamp(0.0, 1.0));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final sizes = _sizes;
    final narrow = MediaQuery.sizeOf(context).width < studioMinWidth;
    final pages = [
      _Panel(child: _LibraryPanel(library: _library, session: session, onPicked: () => setState(() => _page = 1))),
      _Panel(child: _SongsPanel(library: _library, session: session, canEditPlaylists: widget.canEditPlaylists, onEdit: widget.onEdit, onUpload: widget.onUpload)),
      _Panel(child: _NowPlayingPanel(session: session, library: _library, canEditPlaylists: widget.canEditPlaylists, onEdit: widget.onEdit, onUpload: widget.onUpload, onHide: () => setState(() => _page = 1), onFullScreen: _fullScreenLyrics, onPicked: () => setState(() => _page = 1))),
    ];
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(brand: widget.brand, search: _search, onTyped: _typed, onHome: _home, actions: widget.actions, sizes: narrow ? null : sizes, modeSwitch: widget.modeSwitch, compact: narrow),
              Expanded(
                child: narrow
                    ? Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: IndexedStack(index: _page, children: pages))
                    : sizes == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: ResizablePanels(
                              sizes: sizes,
                              left: pages[0],
                              middle: pages[1],
                              right: _Panel(child: _NowPlayingPanel(session: session, library: _library, canEditPlaylists: widget.canEditPlaylists, onEdit: widget.onEdit, onUpload: widget.onUpload, onHide: () => sizes.toggleRight(false), onFullScreen: _fullScreenLyrics)),
                            ),
                          ),
              ),
              if (narrow)
                NavigationBar(
                  key: const Key('studio-pages'),
                  height: 56,
                  selectedIndex: _page,
                  onDestinationSelected: (i) => setState(() => _page = i),
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: 'Library'),
                    NavigationDestination(icon: Icon(Icons.queue_music_outlined), selectedIcon: Icon(Icons.queue_music_rounded), label: 'Songs'),
                    NavigationDestination(icon: Icon(Icons.album_outlined), selectedIcon: Icon(Icons.album_rounded), label: 'Playing'),
                  ],
                ),
              _PlayerBar(session: session, compact: MediaQuery.sizeOf(context).width < 700, onLyrics: _fullScreenLyrics),
            ],
          ),
        ),
      ),
    );
  }
}

/// A rounded panel on the dark page.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: child),
        ),
      );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.brand, required this.search, required this.onTyped, required this.onHome, required this.actions, required this.sizes, this.modeSwitch, this.compact = false});

  final Widget? modeSwitch;
  final bool compact;

  final String brand;
  final TextEditingController search;
  final ValueChanged<String> onTyped;
  final VoidCallback onHome;
  final List<Widget> actions;
  final StudioSizes? sizes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (compact) {
      // A narrow window: the switch and the buttons on one line, the search under them.
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [if (modeSwitch != null) modeSwitch!, const SizedBox(width: 8), ...actions]),
            ),
            const SizedBox(height: 4),
            TextField(
              key: const Key('studio-search'),
              controller: search,
              onChanged: onTyped,
              decoration: InputDecoration(
                hintText: 'What do you want to play?',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHigh,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
      );
    }
    // The search has its own width in the middle and the two sides share the rest, so the last button
    // is against the right edge however wide the window is.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: LayoutBuilder(
        builder: (context, room) => Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Flexible(child: Text(brand, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                  if (modeSwitch != null) ...[const SizedBox(width: 16), modeSwitch!],
                ],
              ),
            ),
            IconButton.filledTonal(key: const Key('studio-home'), tooltip: 'All songs', icon: const Icon(Icons.home_rounded), onPressed: onHome),
            const SizedBox(width: 8),
            SizedBox(
              width: (room.maxWidth * 0.34).clamp(160.0, 420.0),
              child: TextField(
                key: const Key('studio-search'),
                controller: search,
                onChanged: onTyped,
                decoration: InputDecoration(
                  hintText: 'What do you want to play?',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  filled: true,
                  fillColor: theme.colorScheme.surfaceContainerHigh,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ...actions,
                  if (sizes != null)
                    ListenableBuilder(
                      listenable: sizes!,
                      builder: (context, _) => IconButton(
                        key: const Key('studio-right-toggle'),
                        tooltip: sizes!.rightOpen ? 'Hide the song panel' : 'Show the song panel',
                        icon: Icon(Icons.view_sidebar_rounded, color: sizes!.rightOpen ? theme.colorScheme.primary : null),
                        onPressed: sizes!.toggleRight,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryPanel extends StatelessWidget {
  const _LibraryPanel({required this.library, required this.session, this.onPicked});

  final StudioLibrary library;

  /// For the covers.
  final PlaybackSession session;

  /// Called when a playlist, artist or album was chosen (a narrow window then shows the songs).
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final f = library.filter.trim().toLowerCase();
        bool has(String s) => f.isEmpty || s.toLowerCase().contains(f);
        final tiles = <Widget>[];
        switch (library.tab) {
          case LibraryTab.playlists:
            for (final p in library.playlists.where((p) => has(p.name))) {
              final sel = StudioSelection.playlist(p);
              final first = library.playlistFirstSong[p.id];
              tiles.add(_LibraryTile(
                key: ValueKey('lib-playlist-${p.id}'),
                leading: first == null ? const _Tile(icon: Icons.queue_music_rounded) : session.art(first, size: 48, radius: 6),
                title: p.name,
                subtitle: 'Playlist · ${p.songCount} songs',
                selected: library.selection.same(sel),
                onTap: () {
                  library.select(sel);
                  onPicked?.call();
                },
              ));
            }
          case LibraryTab.artists:
            for (final a in library.artists.where((a) => has(a.name))) {
              final sel = StudioSelection.artist(a.name);
              tiles.add(_LibraryTile(
                key: ValueKey('lib-artist-${a.name}'),
                leading: _Tile(letter: a.name, round: true),
                title: a.name,
                subtitle: 'Artist · ${a.songCount} songs',
                selected: library.selection.same(sel),
                onTap: () {
                  library.select(sel);
                  onPicked?.call();
                },
              ));
            }
          case LibraryTab.albums:
            for (final a in library.albums.where((a) => has(a.name) || has(a.artist))) {
              final sel = StudioSelection.album(a.name, a.artist);
              tiles.add(_LibraryTile(
                key: ValueKey('lib-album-${a.name}-${a.artist}'),
                leading: const _Tile(icon: Icons.album_rounded),
                title: a.name,
                subtitle: 'Album · ${a.artist}',
                selected: library.selection.same(sel),
                onTap: () {
                  library.select(sel);
                  onPicked?.call();
                },
              ));
            }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Text('Your library', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (tab, label) in const [(LibraryTab.playlists, 'Playlists'), (LibraryTab.artists, 'Artists'), (LibraryTab.albums, 'Albums')])
                    ChoiceChip(
                      key: ValueKey('lib-tab-${tab.name}'),
                      label: Text(label),
                      selected: library.tab == tab,
                      showCheckmark: false,
                      onSelected: (_) => library.setTab(tab),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                key: const Key('lib-filter'),
                onChanged: library.setFilter,
                decoration: const InputDecoration(hintText: 'Find in your library', prefixIcon: Icon(Icons.filter_list_rounded), isDense: true, border: InputBorder.none),
              ),
            ),
            Expanded(
              child: library.loadingLists && tiles.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : tiles.isEmpty
                      ? Center(child: Text(library.error ?? 'Nothing here.', key: const Key('lib-empty'), style: theme.textTheme.bodySmall))
                      : ListView(padding: const EdgeInsets.only(bottom: 8), children: tiles),
            ),
          ],
        );
      },
    );
  }
}

/// A cover-sized square with an icon or a letter, for what has no picture.
class _Tile extends StatelessWidget {
  const _Tile({this.icon, this.letter, this.round = false});

  final IconData? icon;
  final String? letter;
  final bool round;

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(round ? 24 : 6)),
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, color: Colors.white70)
            : Text((letter ?? '?').isEmpty ? '?' : letter!.characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
      );
}

class _LibraryTile extends StatelessWidget {
  const _LibraryTile({super.key, required this.leading, required this.title, required this.subtitle, required this.selected, required this.onTap});

  final Widget leading;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? Colors.white10 : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: selected ? theme.colorScheme.primary : null, fontWeight: FontWeight.w600)),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ the songs (middle)

class _SongsPanel extends StatefulWidget {
  const _SongsPanel({required this.library, required this.session, this.canEditPlaylists = true, this.onEdit, this.onUpload});

  final StudioLibrary library;
  final PlaybackSession session;
  final bool canEditPlaylists;
  final Future<void> Function(RemoteSong song)? onEdit;
  final Future<void> Function(RemoteSong song)? onUpload;

  @override
  State<_SongsPanel> createState() => _SongsPanelState();
}

class _SongsPanelState extends State<_SongsPanel> {
  final _scroll = ScrollController();

  static const _kView = 'rt.web.compact_list';

  /// One line a song; or two lines with the cover.
  bool _compact = true;

  Future<void> _readView() async {
    try {
      final kept = (await SharedPreferences.getInstance()).getBool(_kView);
      if (mounted && kept != null && kept != _compact) setState(() => _compact = kept);
    } catch (_) {}
  }

  Future<void> _setView(bool compact) async {
    setState(() => _compact = compact);
    try {
      await (await SharedPreferences.getInstance()).setBool(_kView, compact);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _readView();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) widget.library.loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _said(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));

  Future<void> _rowAction(RemoteSong song, String action) async {
    final source = widget.session.source;
    try {
      switch (action) {
        case 'next':
          await source.queueSongs([song.id], playNext: true);
          _said('"${song.title}" plays next.');
        case 'edit':
          await widget.onEdit?.call(song);
        case 'upload':
          await widget.onUpload?.call(song);
        case 'queue':
          await source.queueSongs([song.id]);
          _said('"${song.title}" is in the queue.');
        case 'playlist':
          final lists = widget.library.playlists;
          if (lists.isEmpty) {
            _said('There are no playlists yet.');
            return;
          }
          final chosen = await showDialog<RemotePlaylist>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Add to a playlist'),
              children: [for (final p in lists) SimpleDialogOption(key: ValueKey('add-to-${p.id}'), onPressed: () => Navigator.pop(ctx, p), child: Text(p.name))],
            ),
          );
          if (chosen == null) return;
          await source.addToPlaylist(chosen.id, [song.id]);
          _said('Added to "${chosen.name}".');
      }
    } catch (_) {
      _said('That did not work.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final lib = widget.library;
        final p = widget.session.state;
        final title = lib.query.isNotEmpty ? 'Results for "${lib.query}"' : lib.selection.title;
        final label = lib.query.isNotEmpty ? 'Search' : lib.selection.label;
        final playingHere = p.isPlaying && lib.songs.any((s) => s.id == p.songId);
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [primary.withValues(alpha: 0.28), theme.scaffoldBackgroundColor], stops: const [0, 0.45]),
          ),
          child: LayoutBuilder(builder: (context, box) {
            // The compact list's own columns, as far as there is room for them.
            final artistColumn = _compact && box.maxWidth >= 480;
            final albumColumn = !_compact || box.maxWidth >= 760;
            return CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(CoverCollage.corner), boxShadow: const [BoxShadow(blurRadius: 24, color: Colors.black54)]),
                          child: lib.songs.isNotEmpty ? CoverCollage(songs: lib.songs, session: widget.session, size: 140) : const Icon(Icons.library_music_rounded, size: 56),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: theme.textTheme.labelLarge),
                              Text(title, key: const Key('studio-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 6),
                              Text(
                                '${lib.total} song${lib.total == 1 ? '' : 's'}${lib.totalSeconds > 0 ? ', about ${_long(lib.totalSeconds)}' : ''}',
                                key: const Key('studio-count'),
                                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                    child: Row(
                      children: [
                        IconButton.filled(
                          key: const Key('studio-play-all'),
                          iconSize: 32,
                          style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
                          tooltip: playingHere ? 'Pause' : 'Play',
                          onPressed: !widget.session.enabled || lib.songs.isEmpty ? null : () => playingHere ? widget.session.toggle() : lib.play(),
                          icon: Icon(playingHere ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          key: const Key('studio-shuffle-all'),
                          tooltip: 'Shuffle play',
                          onPressed: !widget.session.enabled || lib.songs.isEmpty
                              ? null
                              : () async {
                                  await widget.session.setShuffle(true);
                                  await lib.play();
                                },
                          icon: const Icon(Icons.shuffle_rounded),
                        ),
                        const Spacer(),
                        PopupMenuButton<bool>(
                          key: const Key('studio-view'),
                          tooltip: 'View as',
                          onSelected: _setView,
                          itemBuilder: (_) => [
                            CheckedPopupMenuItem(key: const Key('view-compact'), value: true, checked: _compact, child: const Text('Compact')),
                            CheckedPopupMenuItem(key: const Key('view-list'), value: false, checked: !_compact, child: const Text('List')),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(_compact ? 'Compact' : 'List', style: theme.textTheme.labelLarge?.copyWith(color: Colors.white70)),
                              const SizedBox(width: 8),
                              Icon(_compact ? Icons.menu_rounded : Icons.format_list_bulleted_rounded, size: 20, color: Colors.white70),
                            ]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: _SongHeader(library: lib, artist: artistColumn, album: albumColumn)),
                if (lib.songs.isEmpty && !lib.loadingSongs)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(child: Text(lib.error ?? 'No songs here.', key: const Key('studio-no-songs'), style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white60))),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: lib.songs.length,
                    itemBuilder: (context, i) => _SongRow(
                      key: ValueKey('song-${lib.songs[i].id}'),
                      compact: _compact,
                      artistColumn: artistColumn,
                      albumColumn: albumColumn,
                      index: i,
                      song: lib.songs[i],
                      session: widget.session,
                      current: p.songId == lib.songs[i].id,
                      canEditPlaylists: widget.canEditPlaylists,
                      canEdit: widget.onEdit != null,
                      canUpload: widget.onUpload != null,
                      onAction: (action) => _rowAction(lib.songs[i], action),
                      onPlay: () => widget.library.play(start: lib.songs[i].id),
                    ),
                  ),
                if (lib.loadingSongs) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            );
          }),
        );
      },
    );
  }
}

class _SongHeader extends StatelessWidget {
  const _SongHeader({required this.library, required this.artist, required this.album});

  final StudioLibrary library;
  final bool artist;
  final bool album;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white60);
    Widget cell(SongSort by, Widget label, {int flex = 0, double? width, Alignment align = Alignment.centerLeft}) {
      final on = library.sort == by;
      final child = InkWell(
        key: ValueKey('sort-${by.name}'),
        onTap: () => library.sortBy(by),
        child: Row(
          mainAxisAlignment: align == Alignment.centerRight ? MainAxisAlignment.end : MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            label,
            if (on) Icon(library.ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 12, color: Theme.of(context).colorScheme.primary),
          ],
        ),
      );
      return width != null ? SizedBox(width: width, child: Align(alignment: align, child: child)) : Expanded(flex: flex, child: Align(alignment: align, child: child));
    }

    return ListenableBuilder(
      listenable: library,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(width: 36, child: Text('#', style: style)),
                cell(SongSort.title, Text('Title', style: style), flex: 5),
                if (artist) cell(SongSort.artist, Text('Artist', style: style), flex: 3),
                if (album) cell(SongSort.album, Text('Album', style: style), flex: 3),
                cell(SongSort.length, Icon(Icons.schedule_rounded, size: 16, color: style?.color), width: 56, align: Alignment.centerRight),
                const SizedBox(width: 32),
              ],
            ),
            const Divider(height: 12),
          ],
        ),
      ),
    );
  }
}

class _SongRow extends StatefulWidget {
  const _SongRow({super.key, required this.index, required this.song, required this.session, required this.current, required this.onPlay, required this.onAction, required this.canEditPlaylists, this.canEdit = false, this.canUpload = false, required this.compact, required this.artistColumn, required this.albumColumn});

  final bool compact;
  final bool artistColumn;
  final bool albumColumn;
  final ValueChanged<String> onAction;
  final bool canEditPlaylists;
  final bool canEdit;
  final bool canUpload;
  final int index;
  final RemoteSong song;
  final PlaybackSession session;
  final bool current;
  final VoidCallback onPlay;

  @override
  State<_SongRow> createState() => _SongRowState();
}

class _SongRowState extends State<_SongRow> {
  bool _over = false;

  /// The menu is open: the button stays (the pointer is over the menu, not the row, and the button must not go).
  bool _menuOpen = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.song;
    final accent = theme.colorScheme.primary;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: InkWell(
        onTap: widget.onPlay,
        child: Container(
          color: _over ? Colors.white10 : Colors.transparent,
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: widget.compact ? 0 : 6),
          // A compact row keeps its height when the menu button comes under the pointer.
          height: widget.compact ? 32 : null,
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: _over
                    ? const Icon(Icons.play_arrow_rounded, size: 20)
                    : widget.current
                        ? Icon(Icons.graphic_eq_rounded, size: 18, color: accent, key: const Key('song-playing-mark'))
                        : Text('${widget.index + 1}', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white60)),
              ),
              Expanded(
                flex: 5,
                child: widget.compact
                    ? Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.current ? accent : null, fontWeight: FontWeight.w600)),
                      )
                    : Row(
                        children: [
                          widget.session.art(s.id, size: 40, radius: 4),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.current ? accent : null, fontWeight: FontWeight.w600)),
                                Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60)),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
              if (widget.artistColumn)
                Expanded(flex: 3, child: Padding(padding: const EdgeInsets.only(right: 12), child: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60)))),
              if (widget.albumColumn) Expanded(flex: 3, child: Text(s.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60))),
              SizedBox(width: 56, child: Text(formatTotalTime(s.durationSeconds), textAlign: TextAlign.right, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60))),
              SizedBox(
                width: 32,
                child: _over || _menuOpen
                    ? PopupMenuButton<String>(
                        key: ValueKey('song-menu-${s.id}'),
                        padding: EdgeInsets.zero,
                        iconSize: widget.compact ? 18 : 20,
                        tooltip: 'More',
                        onOpened: () => _menuOpen = true,
                        onCanceled: () => setState(() => _menuOpen = false),
                        onSelected: (action) {
                          setState(() => _menuOpen = false);
                          widget.onAction(action);
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'next', child: Text('Play next')),
                          const PopupMenuItem(value: 'queue', child: Text('Add to the queue')),
                          if (widget.canEditPlaylists) const PopupMenuItem(value: 'playlist', child: Text('Add to a playlist')),
                          if (widget.canEdit) const PopupMenuItem(value: 'edit', child: Text('Edit details and cover…')),
                          if (widget.canUpload) const PopupMenuItem(value: 'upload', child: Text('Upload to the cloud…')),
                        ],
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ now playing (right)

enum _RightTab { now, lyrics, queue }

class _NowPlayingPanel extends StatefulWidget {
  const _NowPlayingPanel({required this.session, required this.library, required this.onHide, required this.onFullScreen, this.canEditPlaylists = true, this.onPicked, this.onEdit, this.onUpload});

  final PlaybackSession session;

  /// For going to the artist or the album of the song, and the playlists to add it to.
  final StudioLibrary library;
  final bool canEditPlaylists;
  final Future<void> Function(RemoteSong song)? onEdit;
  final Future<void> Function(RemoteSong song)? onUpload;

  /// Called after going to an artist or album (a narrow window then shows the songs).
  final VoidCallback? onPicked;
  final VoidCallback onHide;
  final VoidCallback onFullScreen;

  @override
  State<_NowPlayingPanel> createState() => _NowPlayingPanelState();
}

class _NowPlayingPanelState extends State<_NowPlayingPanel> {
  _RightTab _tab = _RightTab.now;

  // The lyrics of the song playing (kept here, so the preview and the whole lyrics share them).
  int? _lyricsFor;
  List<LyricLine> _synced = const [];
  List<String> _plain = const [];
  String _credit = '';
  bool _loading = false;

  // The queue, read again when the song or the queue changes.
  QueueSnapshot? _queue;
  String? _queueFor;
  bool _queueLoading = false;

  final _lineKeys = <int, GlobalKey>{};
  int _scrolledTo = -2;

  Future<void> _fetch(int id) async {
    _lyricsFor = id;
    setState(() {
      _loading = true;
      _synced = const [];
      _plain = const [];
      _credit = '';
      _lineKeys.clear();
      _scrolledTo = -2;
    });
    try {
      final l = await widget.session.lyrics(id);
      if (!mounted || _lyricsFor != id) return;
      setState(() {
        _synced = l.synced.isNotEmpty ? [for (final x in parseLrc(l.synced)) if (x.text.isNotEmpty) x] : const [];
        _plain = l.plain.split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        _credit = l.source;
      });
    } catch (_) {}
    if (mounted && _lyricsFor == id) setState(() => _loading = false);
  }

  Future<void> _fetchQueue(String key) async {
    _queueFor = key;
    setState(() => _queueLoading = true);
    try {
      final q = await widget.session.source.loadQueue();
      if (!mounted || _queueFor != key) return;
      setState(() => _queue = q);
    } catch (_) {}
    if (mounted && _queueFor == key) setState(() => _queueLoading = false);
  }

  void _openLyrics() => setState(() => _tab = _RightTab.lyrics);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = widget.session.state;
    final id = p.songId;
    final hasSong = id != null && id > 0;
    if (hasSong && id != _lyricsFor && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && id != _lyricsFor) _fetch(id);
      });
    }
    final queueKey = '${p.queueRevision}-${p.songId}-${p.queueLength}';
    if (_tab != _RightTab.lyrics && queueKey != _queueFor && !_queueLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && queueKey != _queueFor) _fetchQueue(queueKey);
      });
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final (tab, label) in const [(_RightTab.now, 'Now playing'), (_RightTab.lyrics, 'Lyrics'), (_RightTab.queue, 'Queue')])
                      ChoiceChip(
                        key: ValueKey('right-tab-${tab.name}'),
                        label: Text(label),
                        selected: _tab == tab,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _tab = tab),
                      ),
                  ],
                ),
              ),
              IconButton(key: const Key('studio-hide-right'), tooltip: 'Hide', icon: const Icon(Icons.close_rounded, size: 18), onPressed: widget.onHide),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: switch (_tab) {
              // Reads the library again when something else is chosen on the left (where the song plays from).
              _RightTab.now => ListenableBuilder(listenable: widget.library, builder: (context, _) => _nowTab(theme, p, hasSong)),
              _RightTab.lyrics => _lyricsTab(theme, p, hasSong),
              _RightTab.queue => _queueTab(theme, p),
            },
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- the song and a few lines of its words

  /// What the menu of the song does: add it to a playlist or the queue, go to its artist or its album.
  Future<void> _songAction(PlaybackState p, String action) async {
    final id = p.songId;
    if (id == null) return;
    final source = widget.session.source;
    final messenger = ScaffoldMessenger.of(context);
    void said(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
    try {
      switch (action) {
        case 'edit':
          await widget.onEdit?.call(RemoteSong(id: id, title: p.title, artist: p.artist, album: p.album));
        case 'upload':
          await widget.onUpload?.call(RemoteSong(id: id, title: p.title, artist: p.artist, album: p.album));
        case 'queue':
          await source.queueSongs([id]);
          said('"${p.title}" is in the queue.');
        case 'next':
          await source.queueSongs([id], playNext: true);
          said('"${p.title}" plays next.');
        case 'artist':
          widget.library.select(StudioSelection.artist(p.artist));
          widget.onPicked?.call();
        case 'album':
          widget.library.select(StudioSelection.album(p.album, p.artist));
          widget.onPicked?.call();
        case 'playlist':
          final lists = widget.library.playlists;
          if (lists.isEmpty) {
            said('There are no playlists yet.');
            return;
          }
          final chosen = await showDialog<RemotePlaylist>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Add to a playlist'),
              children: [for (final l in lists) SimpleDialogOption(key: ValueKey('np-add-to-${l.id}'), onPressed: () => Navigator.pop(ctx, l), child: Text(l.name))],
            ),
          );
          if (chosen == null) return;
          await source.addToPlaylist(chosen.id, [id]);
          said('Added to "${chosen.name}".');
      }
    } catch (_) {
      said('That did not work.');
    }
  }

  Widget _card(ThemeData theme, {required Widget child, Key? key, VoidCallback? onTap, Color? color}) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Material(
          key: key,
          color: color ?? Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: double.infinity, child: child))),
        ),
      );

  Widget _nowTab(ThemeData theme, PlaybackState p, bool hasSong) {
    final id = p.songId;
    // The lines around the one being sung.
    var at = _synced.isEmpty ? -1 : currentLyricLine(_synced, p.positionSeconds * 1000);
    final lines = _synced.isNotEmpty ? [for (final l in _synced) l.text] : _plain;
    if (at < 0) at = 0;
    final lib = widget.library;
    final artist = p.artist.isEmpty ? null : lib.artists.where((a) => a.name == p.artist).firstOrNull;
    final upNext = _queue == null
        ? null
        : () {
            final i = _queue!.items.indexWhere((e) => e.isCurrent);
            return i >= 0 && i + 1 < _queue!.items.length ? _queue!.items[i + 1] : null;
          }();
    return ListView(
      children: [
        // Where the song is playing from, and the buttons of the panel.
        Row(
          children: [
            Expanded(child: Text(lib.query.isNotEmpty ? 'Search' : lib.selection.title, key: const Key('np-context'), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
            if (hasSong) IconButton(key: const Key('np-expand'), tooltip: 'Full-screen lyrics', visualDensity: VisualDensity.compact, icon: const Icon(Icons.open_in_full_rounded, size: 18), onPressed: widget.onFullScreen),
          ],
        ),
        const SizedBox(height: 6),
        if (hasSong)
          LayoutBuilder(
            builder: (context, box) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: widget.session.art(id, size: box.maxWidth, radius: 10),
            ),
          )
        else
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Nothing playing'))),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.title, key: const Key('np-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  Text(p.artist, key: const Key('np-artist'), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70)),
                ],
              ),
            ),
            if (hasSong) ...[
              IconButton(
                key: const Key('np-favorite'),
                tooltip: p.favorite ? 'Remove from favorites' : 'Add to favorites',
                onPressed: widget.session.enabled ? () => widget.session.setFavorite(id!, !p.favorite) : null,
                icon: Icon(p.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: p.favorite ? theme.colorScheme.primary : null),
              ),
              PopupMenuButton<String>(
                key: const Key('np-menu'),
                tooltip: 'More',
                onSelected: (a) => _songAction(p, a),
                itemBuilder: (_) => [
                  if (widget.canEditPlaylists) const PopupMenuItem(value: 'playlist', child: Text('Add to a playlist')),
                  if (widget.onEdit != null) const PopupMenuItem(value: 'edit', child: Text('Edit details and cover…')),
                  if (widget.onUpload != null) const PopupMenuItem(value: 'upload', child: Text('Upload to the cloud…')),
                  const PopupMenuItem(value: 'queue', child: Text('Add to the queue')),
                  const PopupMenuItem(value: 'next', child: Text('Play next')),
                  if (p.artist.isNotEmpty) const PopupMenuItem(value: 'artist', child: Text('Go to the artist')),
                  if (p.album.isNotEmpty) const PopupMenuItem(value: 'album', child: Text('Go to the album')),
                ],
              ),
            ],
          ],
        ),
        if (hasSong) ...[
          _card(
            theme,
            key: const Key('np-lyrics'),
            color: theme.colorScheme.primary.withValues(alpha: 0.22),
            onTap: _openLyrics,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lyrics preview', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                if (_loading)
                  const Text('Looking for the words…')
                else if (lines.isEmpty)
                  Text('No lyrics found for this song.', style: theme.textTheme.bodySmall)
                else
                  for (var i = at; i < lines.length && i < at + 3; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(lines[i], style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: Colors.white.withValues(alpha: i == at ? 1 : 0.55))),
                    ),
              ],
            ),
          ),
          if (p.artist.isNotEmpty)
            _card(
              theme,
              key: const Key('np-artist-card'),
              onTap: () {
                lib.select(StudioSelection.artist(p.artist));
                widget.onPicked?.call();
              },
              child: Row(
                children: [
                  CircleAvatar(radius: 24, backgroundColor: const Color(0xFF2A2A2A), child: Text(p.artist.characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('About the artist', style: theme.textTheme.labelLarge),
                        Text(p.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (artist != null) Text('${artist.songCount} song${artist.songCount == 1 ? '' : 's'} in your library', style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          if (upNext != null)
            _card(
              theme,
              key: const Key('np-next-card'),
              onTap: () => setState(() => _tab = _RightTab.queue),
              child: Row(
                children: [
                  widget.session.art(upNext.song.id, size: 44, radius: 6),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Next in the queue', style: theme.textTheme.labelLarge),
                        Text(upNext.song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(upNext.song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- all the words

  Widget _lyricsTab(ThemeData theme, PlaybackState p, bool hasSong) {
    if (!hasSong) return const Center(child: Text('Nothing playing'));
    if (_loading) return const Center(child: Text('Looking for the words…'));
    if (_synced.isEmpty && _plain.isEmpty) return Center(child: Text('No lyrics found for this song.', key: const Key('lyrics-none'), style: theme.textTheme.bodyMedium));
    final at = _synced.isEmpty ? -1 : currentLyricLine(_synced, p.positionSeconds * 1000);
    // Keeps the line being sung in view.
    if (at >= 0 && at != _scrolledTo) {
      _scrolledTo = at;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _lineKeys[at]?.currentContext;
        if (mounted && ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
      });
    }
    final style = theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.3);
    return Stack(
      children: [
        _lyricsList(theme, at, style),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton.filledTonal(key: const Key('lyrics-full'), tooltip: 'Full-screen lyrics', icon: const Icon(Icons.fullscreen_rounded), onPressed: widget.onFullScreen),
        ),
      ],
    );
  }

  Widget _lyricsList(ThemeData theme, int at, TextStyle? style) {
    return ListView(
      key: const Key('lyrics-list'),
      padding: const EdgeInsets.only(top: 12, bottom: 80),
      children: [
        if (_synced.isNotEmpty)
          for (var i = 0; i < _synced.length; i++)
            InkWell(
              key: _lineKeys.putIfAbsent(i, GlobalKey.new),
              borderRadius: BorderRadius.circular(8),
              onTap: () => widget.session.seek(_synced[i].ms ~/ 1000),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Text(
                  _synced[i].text,
                  key: ValueKey('lyric-$i'),
                  style: style?.copyWith(color: i == at ? Colors.white : Colors.white.withValues(alpha: i < at ? 0.35 : 0.55)),
                ),
              ),
            )
        else
          for (final line in _plain) Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Text(line, style: style?.copyWith(color: Colors.white70))),
        if (_credit.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16, left: 4), child: Text('Lyrics from $_credit', style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54))),
      ],
    );
  }

  // ---------------------------------------------------------------- what plays next

  Widget _queueTab(ThemeData theme, PlaybackState p) {
    final q = _queue;
    if (q == null) return Center(child: _queueLoading ? const CircularProgressIndicator() : const Text('The queue is empty.'));
    if (q.items.isEmpty) return const Center(child: Text('The queue is empty.', key: Key('queue-empty')));
    final current = q.items.indexWhere((i) => i.isCurrent);
    return OpensAtPlaying(
      listKey: const Key('queue-list'),
      count: q.items.length,
      // The player's own position: the list held here can be a song behind.
      current: p.queueLength > 0 ? p.queueIndex : current,
      rowHeight: 52,
      itemBuilder: (context, i) {
        final it = q.items[i];
        final isNow = it.isCurrent;
        return InkWell(
          key: ValueKey('queue-${it.queueItemId}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => widget.session.source.playQueueItem(it.queueItemId),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
            child: Row(
              children: [
                SizedBox(width: 24, child: isNow ? Icon(Icons.graphic_eq_rounded, size: 18, color: theme.colorScheme.primary) : Text('${i + 1}', style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54))),
                const SizedBox(width: 6),
                widget.session.art(it.song.id, size: 40, radius: 4),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(it.song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: isNow ? theme.colorScheme.primary : null)),
                      Text(
                        i > current && current >= 0 && i == current + 1 ? 'Next up · ${it.song.artist}' : it.song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------------------------------ the bar along the bottom

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({required this.session, this.compact = false, this.onLyrics});

  final PlaybackSession session;

  /// Opens the full-screen lyrics.
  final VoidCallback? onLyrics;

  /// A narrow window: the song, play and next, and a thin line for how far it has got.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = session.state;
    final enabled = session.enabled;
    final primary = theme.colorScheme.primary;
    final total = p.durationSeconds <= 0 ? 1 : p.durationSeconds;
    if (compact) {
      return Container(
        key: const Key('bar-compact'),
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: (p.positionSeconds / total).clamp(0.0, 1.0), minHeight: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  if (p.songId != null && p.songId! > 0) session.art(p.songId, size: 44, radius: 6) else const SizedBox(width: 44, height: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.title, key: const Key('bar-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(p.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
                      ],
                    ),
                  ),
                  IconButton(key: const Key('bar-previous'), tooltip: 'Previous', onPressed: enabled ? session.previous : null, icon: const Icon(Icons.skip_previous_rounded)),
                  IconButton.filled(
                    key: const Key('bar-play'),
                    style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                    tooltip: p.isPlaying ? 'Pause' : 'Play',
                    onPressed: enabled ? session.toggle : null,
                    icon: Icon(p.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                  IconButton(key: const Key('bar-next'), tooltip: 'Next', onPressed: enabled ? session.next : null, icon: const Icon(Icons.skip_next_rounded)),
                  IconButton(key: const Key('bar-lyrics-full'), tooltip: 'Full-screen lyrics', onPressed: p.songId == null ? null : onLyrics, icon: const Icon(Icons.lyrics_outlined)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      height: 80,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                if (p.songId != null && p.songId! > 0) session.art(p.songId, size: 56, radius: 6) else const SizedBox(width: 56, height: 56),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.title, key: const Key('bar-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(p.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          key: const Key('bar-shuffle'),
                          tooltip: p.shuffleEnabled ? 'Shuffle is on' : 'Shuffle is off',
                          onPressed: enabled ? () => session.setShuffle(!p.shuffleEnabled) : null,
                          icon: Icon(Icons.shuffle_rounded, color: p.shuffleEnabled ? primary : null),
                        ),
                        IconButton(visualDensity: VisualDensity.compact, key: const Key('bar-previous'), tooltip: 'Previous', onPressed: enabled ? session.previous : null, icon: const Icon(Icons.skip_previous_rounded)),
                        IconButton.filled(
                          key: const Key('bar-play'),
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                          tooltip: p.isPlaying ? 'Pause' : 'Play',
                          onPressed: enabled ? session.toggle : null,
                          icon: Icon(p.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        ),
                        IconButton(visualDensity: VisualDensity.compact, key: const Key('bar-next'), tooltip: 'Next', onPressed: enabled ? session.next : null, icon: const Icon(Icons.skip_next_rounded)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          key: const Key('bar-repeat'),
                          tooltip: 'Repeat: ${p.repeatMode.label}',
                          onPressed: enabled
                              ? () => session.setRepeat(switch (p.repeatMode) {
                                    RepeatMode.off => RepeatMode.queue,
                                    RepeatMode.queue => RepeatMode.one,
                                    RepeatMode.one => RepeatMode.off,
                                  })
                              : null,
                          icon: Icon(p.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: p.repeatMode == RepeatMode.off ? null : primary),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        SizedBox(width: 44, child: Text(formatTotalTime(p.positionSeconds), key: const Key('bar-time'), textAlign: TextAlign.center, style: theme.textTheme.bodySmall)),
                        Expanded(
                          // A short line: the bar along the bottom keeps to a modest height.
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(trackHeight: 4, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5), overlayShape: const RoundSliderOverlayShape(overlayRadius: 10)),
                            child: Slider(
                              key: const Key('bar-seek'),
                              value: p.positionSeconds.clamp(0, total).toDouble(),
                              max: total.toDouble(),
                              onChanged: enabled && p.canSeek && p.durationSeconds > 0 ? (v) => session.seek(v.round()) : null,
                            ),
                          ),
                        ),
                        SizedBox(width: 44, child: Text(formatTotalTime(p.durationSeconds), textAlign: TextAlign.center, style: theme.textTheme.bodySmall)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(key: const Key('bar-lyrics-full'), tooltip: 'Full-screen lyrics', onPressed: p.songId == null ? null : onLyrics, icon: const Icon(Icons.lyrics_outlined)),
                const Icon(Icons.volume_up_rounded, size: 20),
                SizedBox(
                  width: 120,
                  child: Slider(
                    key: const Key('bar-volume'),
                    value: p.volume.clamp(0.0, 1.0),
                    onChanged: enabled ? session.setVolume : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture at the top of a list: the covers of its first songs put together in a square (four different albums when there are
/// that many; with fewer, they repeat so the square is full; one album, just its cover).
class CoverCollage extends StatelessWidget {
  const CoverCollage({super.key, required this.songs, required this.session, required this.size});

  final List<RemoteSong> songs;
  final PlaybackSession session;
  final double size;

  /// How round the picture as a whole is; the four covers inside it are square.
  static const corner = 14.0;

  /// The first songs that have a different cover (the songs of one album share one), at most four.
  static List<RemoteSong> distinct(List<RemoteSong> songs) {
    final seen = <String>{};
    final out = <RemoteSong>[];
    for (final s in songs) {
      if (seen.add('${s.album.toLowerCase()}|${s.artist.toLowerCase()}')) out.add(s);
      if (out.length == 4) break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final covers = distinct(songs);
    if (covers.length <= 1) return session.art(songs.first.id, size: size, radius: corner);
    // Two or three covers: the square is filled by going round them again.
    final tiles = [for (final i in switch (covers.length) { 2 => const [0, 1, 1, 0], 3 => const [0, 1, 2, 0], _ => const [0, 1, 2, 3] }) covers[i]];
    final half = size / 2;
    return ClipRRect(
      key: const Key('studio-cover-collage'),
      borderRadius: BorderRadius.circular(corner),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: [
            for (var row = 0; row < 2; row++)
              Expanded(
                child: Row(
                  children: [
                    for (var col = 0; col < 2; col++) Expanded(child: SizedBox.expand(child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: half, height: half, child: session.art(tiles[row * 2 + col].id, size: half, radius: 0))))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
