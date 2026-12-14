/// The screen of the name clean-up ([proposeNameFixes]): the owner's own songs whose names would change, each to tick, swap or
/// change by hand; one button writes them; the last clean-up can be undone.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'karaoke_names.dart';

/// Where the files before the last clean-up are kept (the app's own storage, not MyKarMid: the songs there are all read).
Future<Directory> nameUndoDir() async => Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}karaoke_name_undo');

/// Gives true when files were changed (or put back): the list of songs is read again.
class KaraokeNamesScreen extends StatefulWidget {
  const KaraokeNamesScreen({super.key, required this.paths, required this.known, required this.undoDir, this.read, this.apply, this.undo});

  /// The numbered songs of MyKarMid.
  final List<String> paths;
  final KnownSongs known;
  final Directory undoDir;
  final Future<List<SongFileInfo>> Function(List<String>)? read;
  final Future<Map<String, String>> Function(List<NameFix>)? apply;
  final Future<int> Function()? undo;

  @override
  State<KaraokeNamesScreen> createState() => _KaraokeNamesScreenState();
}

class _KaraokeNamesScreenState extends State<KaraokeNamesScreen> {
  List<SongFileInfo>? _files;
  List<NameFix> _fixes = const [];
  bool _capitals = true;
  bool _busy = false;
  bool _changed = false;

  /// Songs swapped or written by hand, by path (they stay so when the capitals switch changes).
  final _own = <String, NameFix>{};
  final _off = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await (widget.read ?? readSongFiles)(widget.paths);
    if (!mounted) return;
    setState(() {
      _files = files;
      _own.clear();
      _off.clear();
      _propose();
    });
  }

  /// The proposals, and the songs changed by hand that are no longer proposed (still in the order of the files).
  void _propose() {
    final fixes = proposeNameFixes(_files ?? const [], widget.known, capitals: _capitals);
    final have = {for (final f in fixes) f.path};
    final order = {for (final (i, f) in (_files ?? const <SongFileInfo>[]).indexed) f.path: i};
    _fixes = [...fixes, for (final f in _own.values) if (!have.contains(f.path)) f]..sort((a, b) => (order[a.path] ?? 0).compareTo(order[b.path] ?? 0));
  }

  NameFix _shown(NameFix f) => _own[f.path] ?? f;

  List<NameFix> get _ticked => [for (final f in _fixes) if (!_off.contains(f.path)) _shown(f)];

  Future<void> _write() async {
    final todo = _ticked;
    if (todo.isEmpty) return;
    setState(() => _busy = true);
    final moves = await (widget.apply ?? (f) => applyNameFixes(f, undoDir: widget.undoDir))(todo);
    if (!mounted) return;
    _changed = true;
    final renamed = moves.length;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${todo.length} ${todo.length == 1 ? 'song' : 'songs'} changed${renamed == 0 ? '' : ', $renamed renamed'}.')));
    Navigator.of(context).pop(true);
  }

  Future<void> _putBack() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Undo the last clean-up?'),
        content: const Text('The songs get their old names back, and the title and artist that were written in them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('names-undo-yes'), onPressed: () => Navigator.pop(c, true), child: const Text('Undo')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final n = await (widget.undo ?? () => undoNameFixes(widget.undoDir))();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$n ${n == 1 ? 'song' : 'songs'} put back.')));
    Navigator.of(context).pop(true);
  }

  Future<void> _edit(NameFix f) async {
    final got = await showDialog<(String, String)>(context: context, builder: (_) => _NameDialog(title: f.title, artist: f.artist));
    if (got == null || got.$1.isEmpty || !mounted) return;
    setState(() {
      _own[f.path] = f.copyWith(title: got.$1, artist: got.$2, sure: true);
      _off.remove(f.path);
    });
  }

  static String _why(NameFix f) => switch (f.why) {
        NameWhy.pack => 'As the song pack has it',
        NameWhy.knownArtist => 'The artist is known from other songs',
        NameWhy.repeated => 'The artist of other songs in your folder',
        NameWhy.tags => 'As written inside the file',
        NameWhy.tidy => 'Tidied',
        NameWhy.guess => 'Check: is the artist on the right side?',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final files = _files;
    final ticked = _ticked.length;
    final canUndo = hasNameUndo(widget.undoDir);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _busy ? null : () => Navigator.of(context).pop(_changed)),
          title: const Text('Tidy song names'),
          actions: [
            if (canUndo) TextButton.icon(key: const Key('names-undo'), onPressed: _busy ? null : _putBack, icon: const Icon(Icons.undo_rounded), label: const Text('Undo last')),
          ],
        ),
        body: files == null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text('Reading ${widget.paths.length} songs…'),
                ]),
              )
            : Column(children: [
                SwitchListTile(
                  key: const Key('names-capitals'),
                  title: const Text('A capital letter on each word'),
                  value: _capitals,
                  onChanged: _busy ? null : (v) => setState(() {
                    _capitals = v;
                    _propose();
                  }),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    _fixes.isEmpty
                        ? 'All the names of your own songs (MyKarMid) look right.'
                        : '${_fixes.length} of your ${files.length} songs can be named better. The title and artist are written into each file, and its name changes (the number stays). ⇄ swaps title and artist.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _fixes.length,
                    itemBuilder: (_, i) {
                      final f = _shown(_fixes[i]);
                      final guess = !f.sure;
                      return CheckboxListTile(
                        key: Key('names-row-$i'),
                        value: !_off.contains(f.path),
                        onChanged: _busy ? null : (v) => setState(() => v == true ? _off.remove(f.path) : _off.add(f.path)),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(f.artist.isEmpty ? f.title : '${f.title} — ${f.artist}', key: Key('names-new-$i')),
                        subtitle: Text.rich(TextSpan(children: [
                          TextSpan(text: 'Now: ${f.was}\n'),
                          TextSpan(text: _own.containsKey(f.path) ? 'Changed by you' : _why(f), style: TextStyle(color: guess ? theme.colorScheme.error : theme.colorScheme.primary)),
                        ])),
                        isThreeLine: true,
                        secondary: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (f.artist.isNotEmpty)
                            IconButton(
                              key: Key('names-swap-$i'),
                              tooltip: 'Swap title and artist',
                              icon: const Icon(Icons.swap_horiz_rounded),
                              onPressed: _busy ? null : () => setState(() {
                                _own[f.path] = f.swapped();
                                _off.remove(f.path);
                              }),
                            ),
                          IconButton(key: Key('names-edit-$i'), tooltip: 'Change', icon: const Icon(Icons.edit_rounded), onPressed: _busy ? null : () => _edit(f)),
                        ]),
                      );
                    },
                  ),
                ),
                if (_fixes.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('names-apply'),
                          onPressed: _busy || ticked == 0 ? null : _write,
                          icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_fix_high_rounded),
                          label: Text('Change $ticked ${ticked == 1 ? 'song' : 'songs'}'),
                        ),
                      ),
                    ),
                  ),
              ]),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.artist});

  final String title;
  final String artist;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _title = TextEditingController(text: widget.title);
  late final _artist = TextEditingController(text: widget.artist);

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Title and artist'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const Key('names-edit-title'), controller: _title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
          const SizedBox(height: 8),
          TextField(key: const Key('names-edit-artist'), controller: _artist, decoration: const InputDecoration(labelText: 'Artist')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('names-edit-ok'), onPressed: () => Navigator.pop(context, (_title.text.trim(), _artist.text.trim())), child: const Text('OK')),
        ],
      );
}
