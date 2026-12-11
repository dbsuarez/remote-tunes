/// The library on the TV, like the web player's: the groups on the left (playlists, artists, albums, genres, years, folders, favorites,
/// recent, all songs) and what is in the chosen one on the right, one level deeper at a time. OK on a song plays the list from it; each
/// song also has buttons to play it next or add it to the queue. The pages come from the phone as the list is scrolled.
library;

import 'package:flutter/material.dart';

import '../../core/theme/skin.dart';
import 'tv_display_server.dart';
import 'tv_models.dart';
import 'tv_widgets.dart';

/// A place in the library: what the phone is asked for.
class _Place {
  const _Place(this.kind, this.id, this.title);

  final String kind;
  final String id;
  final String title;

  String get key => '$kind|$id';
}

const _cats = [
  ('playlists', 'Playlists', Icons.queue_music_rounded),
  ('artists', 'Artists', Icons.person_rounded),
  ('albums', 'Albums', Icons.album_rounded),
  ('genres', 'Genres', Icons.category_rounded),
  ('years', 'Years', Icons.calendar_month_rounded),
  ('folders', 'Folders', Icons.folder_rounded),
  ('favorites', 'Favorites', Icons.favorite_rounded),
  ('recent', 'Recently played', Icons.history_rounded),
  ('songs', 'All songs', Icons.music_note_rounded),
];

class TvLibrary extends StatefulWidget {
  const TvLibrary({super.key, required this.display, required this.onAsk, this.registerBack});

  final TvDisplay display;
  final void Function(String what, [Map<String, Object?> more]) onAsk;

  /// Tells the home screen what Back closes first here (a level of the library); it returns true when it did.
  final void Function(bool Function()? closeFirst)? registerBack;

  @override
  State<TvLibrary> createState() => _TvLibraryState();
}

class _TvLibraryState extends State<TvLibrary> {
  late var _stack = <_Place>[
    for (final p in widget.display.libraryAt) _Place(p.kind, p.id, p.title),
    if (widget.display.libraryAt.isEmpty) const _Place('cat', 'playlists', 'Playlists'),
  ];
  final _first = FocusNode(debugLabel: 'tv-library-first');

  @override
  void initState() {
    super.initState();
    widget.registerBack?.call(_back);
    _ensure(_stack.last);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _first.requestFocus();
    });
  }

  @override
  void dispose() {
    // Left for the song that plays: it opens here again.
    if (widget.display.phone != null) widget.display.libraryAt = [for (final p in _stack) (kind: p.kind, id: p.id, title: p.title)];
    widget.registerBack?.call(null);
    _first.dispose();
    super.dispose();
  }

  bool _back() {
    if (_stack.length > 1) {
      setState(() => _stack = _stack.sublist(0, _stack.length - 1));
      return true;
    }
    return false;
  }

  /// Asks for the first page of a place, once.
  void _ensure(_Place p) {
    if (widget.display.lists.containsKey(p.key)) return;
    widget.display.lists[p.key] = TvList();
    widget.onAsk('list', {'kind': p.kind, 'id': p.id, 'offset': 0});
  }

  void _more(_Place p, TvList list) {
    if (list.loading || list.cards.length >= list.total) return;
    list.loading = true;
    widget.onAsk('list', {'kind': p.kind, 'id': p.id, 'offset': list.cards.length});
  }

  void _chooseCat(String id, String title) {
    final p = _Place('cat', id, title);
    _ensure(p);
    setState(() => _stack = [p]);
  }

  void _into(TvCard c) {
    final p = _Place(c.kind, c.id, c.title);
    _ensure(p);
    setState(() => _stack = [..._stack, p]);
  }

  /// Playlists and albums have covers: they are shown as cards; the rest as rows.
  bool _grid(_Place p) => p.kind == 'cat' && (p.id == 'playlists' || p.id == 'albums');

  @override
  Widget build(BuildContext context) {
    final skin = widget.display.skin;
    final ink = tvInk(skin);
    final place = _stack.last;
    final list = widget.display.lists[place.key];
    return Row(
      key: const Key('tv-library'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 360,
          child: ListView(
            children: [
              for (var i = 0; i < _cats.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TvFocus(
                    key: Key('tv-cat-${_cats[i].$1}'),
                    skin: skin,
                    focusNode: i == 0 ? _first : null,
                    onPressed: () => _chooseCat(_cats[i].$1, _cats[i].$2),
                    builder: (_, focused, c) => Row(children: [
                      Icon(_cats[i].$3, size: 34, color: !focused && _stack.first.id == _cats[i].$1 ? skin.primary : c),
                      const SizedBox(width: 16),
                      Expanded(child: Text(_cats[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: !focused && _stack.first.id == _cats[i].$1 ? skin.primary : c, fontSize: 28, fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 32),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(place.title, key: const Key('tv-library-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 44, fontWeight: FontWeight.w800)),
              if (_stack.length > 1) Text(_stack.map((p) => p.title).join('  ›  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.6), fontSize: 22)),
              const SizedBox(height: 14),
              Expanded(child: list == null ? const SizedBox.shrink() : _pane(place, list, skin, ink)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pane(_Place place, TvList list, Skin skin, Color ink) {
    if (list.cards.isEmpty) {
      return Text(list.loading ? 'Looking…' : 'Nothing here.', key: const Key('tv-library-empty'), style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 30));
    }
    if (_grid(place)) {
      return GridView.builder(
        key: const Key('tv-library-grid'),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 16, crossAxisSpacing: 16, childAspectRatio: 0.78),
        itemCount: list.cards.length,
        itemBuilder: (context, i) {
          if (i >= list.cards.length - 8) _more(place, list);
          final c = list.cards[i];
          return TvFocus(
            key: Key('tv-library-item-$i'),
            skin: skin,
            padding: const EdgeInsets.all(10),
            onPressed: () => _into(c),
            builder: (_, __, ink) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(skin.cardRadius - 4),
                    child: SizedBox.expand(child: _art(c, skin, ink, 90)),
                  ),
                ),
                const SizedBox(height: 6),
                Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w700)),
                Text(c.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 20)),
              ],
            ),
          );
        },
      );
    }
    final songs = list.cards.any((c) => c.kind == 'song');
    // A list with songs begins with Play all and Shuffle.
    final head = songs ? 1 : 0;
    return ListView.builder(
      key: const Key('tv-library-rows'),
      itemCount: list.cards.length + head,
      itemBuilder: (context, n) {
        if (head == 1 && n == 0) return _playAllRow(place, skin);
        final i = n - head;
        if (i >= list.cards.length - 12) _more(place, list);
        return _row(place, list.cards[i], i, skin);
      },
    );
  }

  Widget _playAllRow(_Place place, Skin skin) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          TvFocus(
            key: const Key('tv-play-all'),
            skin: skin,
            radius: 40,
            onPressed: () => widget.onAsk('playAll', {'kind': place.kind, 'id': place.id}),
            builder: (_, __, c) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.play_arrow_rounded, color: c, size: 34), const SizedBox(width: 8), Text('Play all', style: TextStyle(color: c, fontSize: 26, fontWeight: FontWeight.w700))]),
          ),
          const SizedBox(width: 14),
          TvFocus(
            key: const Key('tv-shuffle-all'),
            skin: skin,
            radius: 40,
            onPressed: () => widget.onAsk('playAll', {'kind': place.kind, 'id': place.id, 'shuffle': true}),
            builder: (_, __, c) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shuffle_rounded, color: c, size: 30), const SizedBox(width: 8), Text('Shuffle', style: TextStyle(color: c, fontSize: 26, fontWeight: FontWeight.w700))]),
          ),
        ]),
      );

  Widget _art(TvCard c, Skin skin, Color ink, double icon) {
    final fallback = ColoredBox(color: skin.surface, child: Icon(_iconOf(c.kind), size: icon, color: ink.withValues(alpha: 0.6)));
    return c.artUrl == null ? fallback : Image.network(c.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
  }

  IconData _iconOf(String kind) => switch (kind) {
        'playlist' => Icons.queue_music_rounded,
        'artist' => Icons.person_rounded,
        'album' => Icons.album_rounded,
        'folder' => Icons.folder_rounded,
        'group' => Icons.category_rounded,
        _ => Icons.music_note_rounded,
      };

  Widget _row(_Place place, TvCard c, int i, Skin skin) {
    final song = c.kind == 'song';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: TvFocus(
              key: Key('tv-library-item-$i'),
              skin: skin,
              padding: const EdgeInsets.all(8),
              onPressed: () => song ? widget.onAsk('playAll', {'kind': place.kind, 'id': place.id, 'startId': int.tryParse(c.id)}) : _into(c),
              builder: (_, __, ink) => Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 72, height: 72, child: _art(c, skin, ink, 36))),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 28, fontWeight: FontWeight.w700)),
                    Text(c.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 22)),
                  ]),
                ),
                if (!song) Icon(Icons.chevron_right_rounded, color: ink, size: 36),
              ]),
            ),
          ),
          if (song) ...[
            const SizedBox(width: 10),
            _small(skin, Key('tv-next-$i'), Icons.playlist_play_rounded, 'Play next', () => widget.onAsk('queue', {'id': int.tryParse(c.id), 'next': true})),
            const SizedBox(width: 10),
            _small(skin, Key('tv-queue-add-$i'), Icons.playlist_add_rounded, 'Add to the queue', () => widget.onAsk('queue', {'id': int.tryParse(c.id)})),
          ],
        ],
      ),
    );
  }

  Widget _small(Skin skin, Key key, IconData icon, String label, VoidCallback onPressed) => Tooltip(
        message: label,
        child: TvFocus(key: key, skin: skin, circle: true, onPressed: onPressed, builder: (_, __, c) => SizedBox(width: 72, height: 72, child: Icon(icon, size: 36, color: c))),
      );
}
