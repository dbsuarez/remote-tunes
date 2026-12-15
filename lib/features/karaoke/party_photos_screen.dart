/// The kept party collages: each party with its photos, the latest first. A tap opens a photo (swipe for the next); a long
/// press starts choosing several (or a whole party) to share, put in the gallery, hide from the guests' page or delete. A delete
/// can be undone for a few seconds before the files are really gone.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'party_photo_store.dart';

class PartyPhotosScreen extends StatefulWidget {
  const PartyPhotosScreen({super.key, this.store, this.undoFor = const Duration(seconds: 5)});

  /// The photos (a test gives a store of its own folder).
  final PartyPhotoStore? store;

  /// How long a delete can be undone.
  final Duration undoFor;

  @override
  State<PartyPhotosScreen> createState() => _PartyPhotosScreenState();
}

String _size(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '${(bytes / 1024).round()} KB';

String _partyName(KeptParty p) {
  final at = p.at;
  if (at == null) return p.folder ?? 'Earlier photos';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '${months[at.month - 1]} ${at.day}, ${at.year} · $h:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
}

class _PartyPhotosScreenState extends State<PartyPhotosScreen> {
  late final PartyPhotoStore _store = widget.store ?? PartyPhotoStore.at();
  List<KeptParty>? _parties;
  Set<String> _hidden = const {};

  /// Chosen photos (by their file); choosing is on while there are any.
  final _chosen = <String>{};

  /// Deleted but not yet gone (the undo is still offered).
  final _going = <String>{};
  final _pending = <List<KeptPhoto>>[];
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _undo;
  ScaffoldMessengerState? _messenger;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    // A delete still waiting is done now (its undo goes away with the screen).
    for (final photos in [..._pending]) {
      _pending.remove(photos);
      unawaited(_store.delete(photos).then(PhotoActions.scan));
    }
    // Its Undo would do nothing now: taken away once this frame is over (not while the screens are being taken down).
    final messenger = _messenger;
    if (_undo != null && messenger != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (messenger.mounted) messenger.hideCurrentSnackBar();
      });
    }
    super.dispose();
  }

  Future<void> _load() async {
    final parties = await _store.parties();
    final hidden = await _store.hidden();
    if (!mounted) return;
    setState(() {
      _parties = parties;
      _hidden = {...hidden};
      _chosen.removeWhere((f) => !parties.any((p) => p.photos.any((x) => x.file == f)));
    });
  }

  List<KeptParty> get _shown => [
        for (final p in _parties ?? const <KeptParty>[])
          if (p.photos.any((x) => !_going.contains(x.file))) KeptParty(folder: p.folder, at: p.at, photos: [for (final x in p.photos) if (!_going.contains(x.file)) x]),
      ];

  List<KeptPhoto> get _chosenPhotos => [for (final p in _shown) for (final x in p.photos) if (_chosen.contains(x.file)) x];

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Takes [photos] off the screen at once; the files go when the undo is gone.
  void _delete(List<KeptPhoto> photos) {
    if (photos.isEmpty) return;
    final files = {for (final p in photos) p.file};
    setState(() {
      _going.addAll(files);
      _chosen.removeAll(files);
      _pending.add(photos);
    });
    final messenger = _messenger = ScaffoldMessenger.of(context)..removeCurrentSnackBar();
    final undo = _undo = messenger.showSnackBar(SnackBar(
      key: const Key('photos-undo-bar'),
      duration: widget.undoFor,
      // (A bar with a button stays until it is tapped, unless told otherwise.)
      persist: false,
      content: Text(photos.length == 1 ? 'Photo deleted.' : '${photos.length} photos deleted.'),
      action: SnackBarAction(label: 'Undo', onPressed: () {}),
    ));
    unawaited(undo.closed.then((why) async {
      if (identical(_undo, undo)) _undo = null;
      // (Already done when the screen was left.)
      if (!_pending.remove(photos)) return;
      if (why == SnackBarClosedReason.action) {
        if (mounted) setState(() => _going.removeAll(files));
        return;
      }
      final gone = await _store.delete(photos);
      // The gallery forgets them too.
      unawaited(PhotoActions.scan(gone));
      if (mounted) {
        _going.removeAll(files);
        await _load();
      }
    }));
  }

  Future<void> _deleteParty(KeptParty party) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this party\'s photos?'),
        content: Text('${party.photos.length} photo${party.photos.length == 1 ? '' : 's'} of ${_partyName(party)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('photos-delete-party-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true && mounted) _delete(party.photos);
  }

  Future<void> _hide(List<KeptPhoto> photos, bool hide) async {
    await _store.setHidden([for (final p in photos) p.file], hide);
    final now = {...await _store.hidden()};
    if (!mounted) return;
    setState(() {
      _hidden = now;
      _chosen.clear();
    });
    _say(hide ? 'Hidden from the guests\' page.' : 'Guests can see ${photos.length == 1 ? 'it' : 'them'} again.');
  }

  Future<void> _share(List<KeptPhoto> photos) async {
    if (!await PhotoActions.share([for (final p in photos) p.path]) && mounted) _say('They could not be shared.');
  }

  Future<void> _gallery(List<KeptPhoto> photos) async {
    await PhotoActions.scan([for (final p in photos) p.path]);
    if (mounted) _say(photos.length == 1 ? 'It is in the Gallery now.' : 'They are in the Gallery now.');
  }

  void _toggle(KeptPhoto p) => setState(() => _chosen.contains(p.file) ? _chosen.remove(p.file) : _chosen.add(p.file));

  Future<void> _open(KeptParty party, int at) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _PhotoViewer(
        photos: party.photos,
        start: at,
        hidden: _hidden,
        onHide: (p, hide) => _hide([p], hide),
        onShare: (p) => _share([p]),
        onGallery: (p) => _gallery([p]),
        onDelete: (p) => _delete([p]),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final parties = _shown;
    final choosing = _chosen.isNotEmpty;
    final chosen = _chosenPhotos;
    final allHidden = chosen.isNotEmpty && chosen.every((p) => _hidden.contains(p.file));
    final count = parties.fold(0, (a, p) => a + p.photos.length);
    return PopScope(
      canPop: !choosing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_chosen.clear);
      },
      child: Scaffold(
        appBar: choosing
            ? AppBar(
                leading: IconButton(key: const Key('photos-choose-off'), tooltip: 'Done', icon: const Icon(Icons.close_rounded), onPressed: () => setState(_chosen.clear)),
                title: Text('${chosen.length} chosen'),
                actions: [
                  IconButton(
                    key: const Key('photos-hide'),
                    tooltip: allHidden ? 'Show to guests' : 'Hide from guests',
                    icon: Icon(allHidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => _hide(chosen, !allHidden),
                  ),
                  IconButton(key: const Key('photos-share'), tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: () => _share(chosen)),
                  IconButton(key: const Key('photos-gallery'), tooltip: 'Put in the Gallery', icon: const Icon(Icons.add_photo_alternate_rounded), onPressed: () => _gallery(chosen)),
                  IconButton(key: const Key('photos-delete'), tooltip: 'Delete', icon: const Icon(Icons.delete_rounded), onPressed: () => _delete(chosen)),
                ],
              )
            : AppBar(title: const Text('Party photos')),
        body: _parties == null
            ? const Center(child: CircularProgressIndicator())
            : parties.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No kept photos yet.\n\nTurn on Photo collage and Keep the photos in the party settings: each song\'s collage is kept here.', key: Key('photos-none'), textAlign: TextAlign.center),
                    ),
                  )
                : CustomScrollView(
                    key: const Key('photos-list'),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Text(
                            '$count photo${count == 1 ? '' : 's'} from ${parties.length} part${parties.length == 1 ? 'y' : 'ies'} · ${_size(parties.fold(0, (a, p) => a + p.bytes))}${choosing ? '' : ' · Hold a photo to choose several'}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                      for (final party in parties) ...[
                        SliverToBoxAdapter(child: _header(party, choosing)),
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          sliver: SliverGrid(
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 180, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: 4 / 3.4),
                            delegate: SliverChildBuilderDelegate(
                              (context, i) {
                                final p = party.photos[i];
                                return _Tile(
                                  key: ValueKey('photo-${p.file}'),
                                  photo: p,
                                  store: _store,
                                  hidden: _hidden.contains(p.file),
                                  chosen: _chosen.contains(p.file),
                                  choosing: choosing,
                                  onTap: () => choosing ? _toggle(p) : _open(party, i),
                                  onLongPress: () => _toggle(p),
                                );
                              },
                              childCount: party.photos.length,
                            ),
                          ),
                        ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  ),
      ),
    );
  }

  Widget _header(KeptParty party, bool choosing) {
    final files = {for (final p in party.photos) p.file};
    final all = files.every(_chosen.contains);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_partyName(party), style: theme.textTheme.titleSmall),
                Text('${party.photos.length} photo${party.photos.length == 1 ? '' : 's'} · ${_size(party.bytes)}', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (choosing)
            TextButton(
              key: Key('photos-party-all-${party.folder}'),
              onPressed: () => setState(() => all ? _chosen.removeAll(files) : _chosen.addAll(files)),
              child: Text(all ? 'None' : 'All'),
            )
          else
            PopupMenuButton<String>(
              key: Key('photos-party-menu-${party.folder}'),
              tooltip: 'This party',
              onSelected: (v) => switch (v) {
                'choose' => setState(() => _chosen.addAll(files)),
                'hide' => _hide(party.photos, true),
                'show' => _hide(party.photos, false),
                'share' => _share(party.photos),
                _ => _deleteParty(party),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'choose', child: Text('Choose them all')),
                if (!files.every(_hidden.contains)) const PopupMenuItem(value: 'hide', child: Text('Hide all from guests')),
                if (files.any(_hidden.contains)) const PopupMenuItem(value: 'show', child: Text('Show all to guests')),
                const PopupMenuItem(value: 'share', child: Text('Share all')),
                const PopupMenuItem(key: Key('photos-delete-party'), value: 'delete', child: Text('Delete this party\'s photos')),
              ],
            ),
        ],
      ),
    );
  }
}

/// A photo in the grid: its small picture, a mark when it is hidden from guests, and a tick while choosing.
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.photo, required this.store, required this.hidden, required this.chosen, required this.choosing, required this.onTap, required this.onLongPress});

  final KeptPhoto photo;
  final PartyPhotoStore store;
  final bool hidden, chosen, choosing;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: photo.title,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 120),
                padding: EdgeInsets.all(chosen ? 8 : 0),
                child: ClipRRect(borderRadius: BorderRadius.circular(chosen ? 6 : 0), child: _Small(photo: photo, store: store)),
              ),
            ),
            if (hidden)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  key: const Key('photo-hidden-mark'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(10)),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.visibility_off_rounded, size: 14, color: Colors.white), SizedBox(width: 4), Text('Hidden', style: TextStyle(fontSize: 11, color: Colors.white))]),
                ),
              ),
            if (choosing)
              Positioned(
                right: 6,
                top: 6,
                child: Icon(chosen ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: chosen ? scheme.primary : Colors.white, shadows: const [Shadow(blurRadius: 4)]),
              ),
          ],
        ),
      ),
    );
  }
}

/// The small picture (made once, kept), with a plain box while it is being made.
class _Small extends StatefulWidget {
  const _Small({required this.photo, required this.store});

  final KeptPhoto photo;
  final PartyPhotoStore store;

  @override
  State<_Small> createState() => _SmallState();
}

class _SmallState extends State<_Small> {
  late Future<File?> _file = widget.store.thumb(widget.photo);

  @override
  void didUpdateWidget(_Small old) {
    super.didUpdateWidget(old);
    if (old.photo.file != widget.photo.file || old.photo.changed != widget.photo.changed) _file = widget.store.thumb(widget.photo);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<File?>(
        future: _file,
        builder: (context, snap) {
          final f = snap.data;
          if (f == null) {
            return ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest, child: snap.connectionState == ConnectionState.done ? const Icon(Icons.broken_image_outlined) : null);
          }
          return Image.file(f, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined));
        },
      );
}

/// One party's photos, full size: swipe from one to the next; share, put in the gallery, hide from guests or delete.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.photos, required this.start, required this.hidden, required this.onHide, required this.onShare, required this.onGallery, required this.onDelete});

  final List<KeptPhoto> photos;
  final int start;
  final Set<String> hidden;
  final Future<void> Function(KeptPhoto p, bool hide) onHide;
  final Future<void> Function(KeptPhoto p) onShare;
  final Future<void> Function(KeptPhoto p) onGallery;
  final void Function(KeptPhoto p) onDelete;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final List<KeptPhoto> _photos = [...widget.photos];
  late final Set<String> _hidden = {...widget.hidden};
  late final _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  KeptPhoto get _now => _photos[_at.clamp(0, _photos.length - 1)];

  @override
  Widget build(BuildContext context) {
    final p = _now;
    final hidden = _hidden.contains(p.file);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(p.title.isEmpty ? 'Photo' : p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('viewer-hide'),
            tooltip: hidden ? 'Show to guests' : 'Hide from guests',
            icon: Icon(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded),
            onPressed: () async {
              await widget.onHide(p, !hidden);
              setState(() => hidden ? _hidden.remove(p.file) : _hidden.add(p.file));
            },
          ),
          IconButton(key: const Key('viewer-share'), tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: () => widget.onShare(p)),
          IconButton(key: const Key('viewer-gallery'), tooltip: 'Put in the Gallery', icon: const Icon(Icons.add_photo_alternate_rounded), onPressed: () => widget.onGallery(p)),
          IconButton(
            key: const Key('viewer-delete'),
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_rounded),
            onPressed: () {
              widget.onDelete(p);
              if (_photos.length == 1) return Navigator.pop(context);
              setState(() {
                _photos.remove(p);
                _at = _at.clamp(0, _photos.length - 1);
              });
            },
          ),
        ],
      ),
      body: PageView.builder(
        key: const Key('viewer-pages'),
        controller: _pages,
        itemCount: _photos.length,
        onPageChanged: (i) => setState(() => _at = i),
        itemBuilder: (context, i) => InteractiveViewer(
          maxScale: 4,
          child: Center(child: Image.file(File(_photos[i].path), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48))),
        ),
      ),
      bottomNavigationBar: hidden
          ? const SafeArea(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text('Hidden from the guests\' page', key: Key('viewer-hidden-note'), textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              ),
            )
          : null,
    );
  }
}
