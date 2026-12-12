/// Makes a songbook to print: which songs, by title or by artist, and where the PDF goes.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../backup/backup_screen.dart' show writeNewFile;
import '../library/folder_browser.dart';
import '../tv/tv_log.dart';
import 'machine_numbers.dart';
import 'party_rules.dart' show PartyRules;
import 'party_server.dart' show PartySong;
import 'songbook_pdf.dart';

const defaultBookFolder = '/storage/emulated/0/RemoteTunes/Songbooks';

/// A book made on another isolate, so that the screen does not stand still.
Future<({Uint8List bytes, int pages})> _makeAside(List<BookSong> songs, String name, BookOrder order) => Isolate.run(() => songbookPdf(songs, name: name, order: order));

/// A song for the book. One of the owner's own files has its artist in its name.
BookSong bookSongOf(PartySong s) {
  final cut = s.artist.isEmpty ? s.title.lastIndexOf(' - ') : -1;
  return cut > 0 ? (number: s.number, title: s.title.substring(0, cut).trim(), artist: s.title.substring(cut + 3).trim()) : (number: s.number, title: s.title, artist: s.artist);
}

/// The songs that have a number of [m]'s, under that number (the smallest when there are several); the others are left out.
List<BookSong> withMachineNumbers(List<BookSong> songs, MachineNumbers m) => [
      for (final s in songs)
        if (m.theirsOf(s.number) case final t when t.isNotEmpty) (number: t.first, title: s.title, artist: s.artist),
    ];

/// [machineFirst]: the book starts on the other machine's numbers (the keypads take them now).
Future<void> showSongbookDialog(BuildContext context, {required List<PartySong> songs, String partyName = PartyRules.partyDefault, bool machineFirst = false}) =>
    showDialog<void>(context: context, builder: (_) => SongbookDialog(songs: [for (final s in songs) bookSongOf(s)], partyName: partyName, machineFirst: machineFirst));

enum _Which { all, letter, artist }

class SongbookDialog extends StatefulWidget {
  const SongbookDialog({super.key, required this.songs, this.partyName = PartyRules.partyDefault, this.folder = defaultBookFolder, this.make = _makeAside, this.save, this.machineFirst = false});

  /// Starts on the other machine's numbers (when there are any).
  final bool machineFirst;

  final List<BookSong> songs;
  final String partyName;
  final String folder;
  final Future<({Uint8List bytes, int pages})> Function(List<BookSong> songs, String name, BookOrder order) make;

  /// Writes the book (a test keeps it).
  final Future<String> Function(String folder, String fileName, Uint8List bytes)? save;

  @override
  State<SongbookDialog> createState() => _SongbookDialogState();
}

class _SongbookDialogState extends State<SongbookDialog> {
  late String _name = '${widget.partyName} Songbook';
  late String _folder = widget.folder;
  BookOrder _order = BookOrder.title;

  /// The other machine's numbers (null: there are none, the book has ours).
  final MachineNumbers? _machine = MachineNumbers.current;
  late bool _theirs = widget.machineFirst && _machine != null;
  _Which _which = _Which.all;
  String _letter = 'A';
  String _artist = '';
  bool _busy = false;
  String? _problem;
  ({String path, int songs, int pages})? _done;
  List<BookSong> _chosen = const [];

  @override
  void initState() {
    super.initState();
    _choose();
  }

  void _choose() {
    _problem = null;
    _chosen = _which == _Which.artist && _artist.trim().isEmpty
        ? const []
        : bookSongs(_theirs ? withMachineNumbers(widget.songs, _machine!) : widget.songs, order: _order, letter: _which == _Which.letter ? _letter : '', artist: _which == _Which.artist ? _artist : '');
  }

  Future<String> _saveFile(String folder, String fileName, Uint8List bytes) async {
    await Directory(folder).create(recursive: true);
    return (await writeNewFile(folder, fileName, bytes)).path;
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final songs = _chosen;
      final name = _name.trim().isEmpty ? 'Karaoke Songbook' : _name.trim();
      final book = await widget.make(songs, name, _order);
      final part = switch (_which) { _Which.all => '', _Which.letter => ', ${_letter == '#' ? '0-9' : _letter}', _Which.artist => ', ${_artist.trim()}' } +
          (_theirs ? ', ${_machine!.name} numbers' : '');
      final file = '$name (${_order.label.toLowerCase()}$part).pdf'.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ');
      final path = await (widget.save ?? _saveFile)(_folder, file, book.bytes);
      if (mounted) setState(() => _done = (path: path, songs: songs.length, pages: book.pages));
    } catch (e) {
      logProblem('songbook: making it', e);
      if (mounted) setState(() => _problem = 'The songbook could not be saved there. Choose another folder, and check that the phone is not full.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickFolder() async {
    final folder = await showFolderBrowser(context, title: 'Where the songbook goes', action: 'Use this folder', showTypes: const {'pdf'}, needsAllFiles: true);
    if (folder != null && mounted) setState(() => _folder = folder);
  }

  /// A folder as it is said: without the phone's own part.
  static String _said(String path) => path.replaceFirst('/storage/emulated/0/', '');

  @override
  Widget build(BuildContext context) {
    final dim = Theme.of(context).textTheme.bodySmall;
    if (_done case final done?) {
      return AlertDialog(
        title: const Text('The songbook is ready'),
        content: Text('${done.songs} ${done.songs == 1 ? 'song' : 'songs'} on ${done.pages} ${done.pages == 1 ? 'page' : 'pages'}.\n\n${p.basename(done.path)}\nin ${_said(p.dirname(done.path))}', key: const Key('book-done')),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      );
    }
    final n = _chosen.length, pages = bookPages(n);
    return AlertDialog(
      title: const Text('Make a songbook'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(key: const Key('book-name'), initialValue: _name, maxLength: 40, enabled: !_busy, decoration: const InputDecoration(labelText: 'Name on the pages'), onChanged: (v) => _name = v),
              const SizedBox(height: 4),
              const Text('Sorted'),
              Wrap(spacing: 8, children: [
                for (final o in BookOrder.values)
                  ChoiceChip(
                      key: Key('book-${o.name}'),
                      label: Text(o.label),
                      selected: _order == o,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() {
                                _order = o;
                                _choose();
                              })),
              ]),
              if (_machine case final m?) ...[
                const SizedBox(height: 8),
                const Text('Numbers'),
                Wrap(spacing: 8, children: [
                  for (final (theirs, label) in [(false, 'Ours'), (true, m.name)])
                    ChoiceChip(
                        key: Key('book-numbers-${theirs ? 'theirs' : 'ours'}'),
                        label: Text(label),
                        selected: _theirs == theirs,
                        onSelected: _busy
                            ? null
                            : (_) => setState(() {
                                  _theirs = theirs;
                                  _choose();
                                })),
                ]),
                if (_theirs) Text('Only the songs that have a ${m.name} number are in the book. The others are found by their title.', key: const Key('book-numbers-help'), style: dim),
              ],
              const SizedBox(height: 8),
              const Text('Songs'),
              Wrap(spacing: 8, children: [
                for (final (w, label) in const [(_Which.all, 'All'), (_Which.letter, 'One letter'), (_Which.artist, 'One artist')])
                  ChoiceChip(
                      key: Key('book-which-${w.name}'),
                      label: Text(label),
                      selected: _which == w,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() {
                                _which = w;
                                _choose();
                              })),
              ]),
              if (_which == _Which.letter)
                DropdownButton<String>(
                  key: const Key('book-letter'),
                  value: _letter,
                  items: [for (final l in [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''), '#']) DropdownMenuItem(value: l, child: Text(l == '#' ? '0-9 and the rest' : l))],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _letter = v!;
                            _choose();
                          }),
                ),
              if (_which == _Which.artist)
                TextFormField(
                    key: const Key('book-artist'),
                    initialValue: _artist,
                    enabled: !_busy,
                    decoration: const InputDecoration(hintText: 'The name, or a part of it'),
                    onChanged: (v) => setState(() {
                          _artist = v;
                          _choose();
                        })),
              const SizedBox(height: 12),
              Text(n == 0 ? (_which == _Which.artist && _artist.trim().isEmpty ? 'Type an artist.' : 'There are no such songs.') : '$n ${n == 1 ? 'song' : 'songs'}, about $pages ${pages == 1 ? 'page' : 'pages'} (A4).', key: const Key('book-count')),
              if (pages > 100) Text('That is a lot to print. It is good to look through on a screen; for paper, one letter or artist is handier.', style: dim),
              ListTile(
                key: const Key('book-folder'),
                contentPadding: EdgeInsets.zero,
                enabled: !_busy,
                leading: const Icon(Icons.folder_rounded),
                title: const Text('Saved in'),
                subtitle: Text(_said(_folder)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickFolder,
              ),
              if (_problem case final problem?) Text(problem, key: const Key('book-problem'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('book-make'),
          onPressed: _busy || n == 0 ? null : _make,
          child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Make it'),
        ),
      ],
    );
  }
}
