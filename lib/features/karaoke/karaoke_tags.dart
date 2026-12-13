/// Editing the title and the artist written inside a `.kar` or `.mid` file.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'karaoke_library.dart' show songNameOf;
import 'song_pack.dart' show readSongBytes;
import 'midi_file.dart';

/// Opens a window with the title and the artist of the song at [path]; Save writes them into the file itself (the old ones are
/// replaced). Says what happened at the bottom of the screen. Gives true when the file was changed.
Future<bool> editKaraokeTags(BuildContext context, String path, {Future<Uint8List> Function(String)? read, Future<void> Function(String, Uint8List)? write}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final MidiFile file;
  try {
    file = MidiFile.parse(await (read ?? readSongBytes)(path), fallbackTitle: songNameOf(path));
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('This file could not be read. It may be damaged.')));
    return false;
  }
  if (!context.mounted) return false;
  final result = await showDialog<(String, String)>(
    context: context,
    builder: (_) => _TagsDialog(title: file.title, artist: file.artist),
  );
  if (result == null) return false;
  try {
    final bytes = file.withTags(title: result.$1, artist: result.$2);
    await (write ?? (p, b) => File(p).writeAsBytes(b, flush: true))(path, bytes);
    messenger?.showSnackBar(const SnackBar(content: Text('Saved in the file.')));
    return true;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('The file could not be saved. Is it on a card the app may not write to?')));
    return false;
  }
}

class _TagsDialog extends StatefulWidget {
  const _TagsDialog({required this.title, required this.artist});

  final String title;
  final String artist;

  @override
  State<_TagsDialog> createState() => _TagsDialogState();
}

class _TagsDialogState extends State<_TagsDialog> {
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
    scrollable: true, // a phone on its side is low
        title: const Text('Title and artist'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(key: const Key('tags-title'), controller: _title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 8),
            TextField(key: const Key('tags-artist'), controller: _artist, decoration: const InputDecoration(labelText: 'Artist')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('tags-save'), onPressed: () => Navigator.pop(context, (_title.text.trim(), _artist.text.trim())), child: const Text('Save in the file')),
        ],
      );
}
