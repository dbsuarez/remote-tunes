/// Editing one song of the Cloud Library: its details and its cover, in one window (the phone's Cloud Library and the web
/// studio use the same one).
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'cloud_models.dart';
import 'cloud_service.dart';

/// What the window gives back: the song with its new details, and, when a new picture was chosen, that picture (and whether it
/// goes to the other songs of the album as well).
class CloudSongEdit {
  const CloudSongEdit(this.song, {this.cover, this.wholeAlbum = false});

  final CloudSong song;
  final Uint8List? cover;
  final bool wholeAlbum;
}

class CloudSongEditDialog extends StatefulWidget {
  const CloudSongEditDialog({super.key, required this.song, this.coverUrl, this.pickCover, this.albumSongs = 1});

  final CloudSong song;

  /// The cover the song has now (a public link), if any.
  final String? coverUrl;

  /// Chooses a picture (null: a cover cannot be changed here). Gives its bytes, or null when nothing was chosen.
  final Future<Uint8List?> Function()? pickCover;

  /// How many songs the album has (this one included): above one, the new cover can go to all of them.
  final int albumSongs;

  @override
  State<CloudSongEditDialog> createState() => _CloudSongEditDialogState();
}

class _CloudSongEditDialogState extends State<CloudSongEditDialog> {
  late final _title = TextEditingController(text: widget.song.title);
  late final _artist = TextEditingController(text: widget.song.artist);
  late final _album = TextEditingController(text: widget.song.album);
  late final _genre = TextEditingController(text: widget.song.genre);
  late final _year = TextEditingController(text: widget.song.year?.toString() ?? '');
  late final _track = TextEditingController(text: widget.song.track?.toString() ?? '');
  String? _problem;
  Uint8List? _cover;
  bool _wholeAlbum = true;

  @override
  void dispose() {
    for (final c in [_title, _artist, _album, _genre, _year, _track]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _choose() async {
    final pick = widget.pickCover;
    if (pick == null) return;
    Uint8List? bytes;
    try {
      bytes = await pick();
    } catch (_) {
      if (mounted) setState(() => _problem = "That picture couldn't be opened.");
      return;
    }
    if (bytes == null || !mounted) return;
    if (CloudLibraryService.coverType(bytes) == null) {
      setState(() => _problem = 'Pick a JPG or PNG picture.');
      return;
    }
    setState(() {
      _cover = bytes;
      _problem = null;
    });
  }

  void _save() {
    final title = _title.text.trim();
    final yearText = _year.text.trim();
    final trackText = _track.text.trim();
    final year = int.tryParse(yearText);
    final track = int.tryParse(trackText);
    String? problem;
    if (title.isEmpty) {
      problem = 'A song needs a title.';
    } else if (yearText.isNotEmpty && (year == null || year < 1000 || year > 2999)) {
      problem = 'The year is four digits, like 1999.';
    } else if (trackText.isNotEmpty && (track == null || track < 1 || track > 999)) {
      problem = 'The track is a number from 1 to 999.';
    }
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.pop(
      context,
      CloudSongEdit(
        widget.song.copyWith(
          title: title,
          artist: _artist.text.trim(),
          album: _album.text.trim(),
          genre: _genre.text.trim(),
          year: year,
          track: track,
          clearYear: yearText.isEmpty,
          clearTrack: trackText.isEmpty,
        ),
        cover: _cover,
        wholeAlbum: _cover != null && widget.albumSongs > 1 && _wholeAlbum,
      ),
    );
  }

  Widget _picture() {
    const size = 84.0;
    Widget placeholder() => Container(width: size, height: size, color: Colors.white12, child: const Icon(Icons.music_note_rounded, size: 36));
    final cover = _cover;
    final url = widget.coverUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: cover != null
          ? Image.memory(cover, key: const Key('cloud-edit-new-cover'), width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder())
          : url != null
              ? Image.network(url, key: const Key('cloud-edit-old-cover'), width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder())
              : placeholder(),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget field(String key, String label, TextEditingController c, {TextInputType? type}) => TextField(
          key: Key(key),
          controller: c,
          keyboardType: type,
          decoration: InputDecoration(labelText: label, isDense: true),
        );
    return AlertDialog(
      title: const Text('Edit info'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The cover, and the way to change it.
              Row(
                children: [
                  _picture(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: widget.pickCover == null
                        ? const Text('A cover is changed from a computer or a phone that can pick pictures.')
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OutlinedButton.icon(key: const Key('cloud-edit-cover'), onPressed: _choose, icon: const Icon(Icons.image_outlined), label: Text(_cover == null ? 'Change cover…' : 'Choose another…')),
                              if (_cover != null)
                                TextButton(key: const Key('cloud-edit-cover-undo'), onPressed: () => setState(() => _cover = null), child: const Text('Keep the old cover')),
                            ],
                          ),
                  ),
                ],
              ),
              if (_cover != null && widget.albumSongs > 1)
                CheckboxListTile(
                  key: const Key('cloud-edit-cover-album'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _wholeAlbum,
                  onChanged: (v) => setState(() => _wholeAlbum = v ?? false),
                  title: Text('Also for the other ${widget.albumSongs - 1} song${widget.albumSongs == 2 ? '' : 's'} of this album'),
                ),
              const SizedBox(height: 8),
              field('cloud-edit-title', 'Title', _title),
              field('cloud-edit-artist', 'Artist', _artist),
              field('cloud-edit-album', 'Album', _album),
              field('cloud-edit-genre', 'Genre', _genre),
              Row(
                children: [
                  Expanded(child: field('cloud-edit-year', 'Year', _year, type: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(child: field('cloud-edit-track', 'Track', _track, type: TextInputType.number)),
                ],
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_problem!, key: const Key('cloud-edit-problem'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('cloud-edit-save'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
