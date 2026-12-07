/// What can only be done to a song of this phone's own library (change its details, mark it as an audiobook, remove it), in
/// one place, so that every song menu (the lists, search, folders, the queue, Now Playing) can offer the same.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/protocol/library_models.dart';
import '../../core/song_list_style.dart';
import '../../data/repositories/library_repository.dart';
import '../../providers/connection_providers.dart';
import '../../providers/library_providers.dart';
import '../cloud/cloud_upload_flow.dart';
import '../library/cover_picker.dart';
import '../library/tag_writer.dart';
import 'group_info_dialog.dart';
import 'music_browser.dart';
import 'music_source.dart';
import 'song_art.dart';
import 'song_info_dialog.dart';

ProviderContainer _container(BuildContext context) => ProviderScope.containerOf(context, listen: false);

void _say(ScaffoldMessengerState? messenger, String text) => messenger
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Keeps the new details: in the library, in the queue (so what is playing shows them at once) and, if asked, in the file.
/// [SongInfoEdit.fileNote] says afterwards what happened to the file. False if the song is gone or the title is empty.
Future<bool> saveSongInfo(ProviderContainer ref, int songId, SongInfoEdit e) async {
  final library = ref.read(libraryRepositoryProvider);
  final saved = await library.updateSongInfo(songId, title: e.title, artist: e.artist, album: e.album, trackNumber: e.trackNumber);
  if (!saved) return false;
  // A chosen cover (from the phone or the look-up) goes on this song, or on its folder.
  if (e.cover != null) {
    final import = await ref.read(importServiceProvider.future);
    final ids = e.coverForFolder ? await import.songsInSameFolder(songId) : [songId];
    await import.setCoverOf(ids, e.cover!.bytes, e.cover!.ext);
    SongArt.forgetAll();
  }
  final row = await library.songById(songId);
  if (row != null) {
    final song = row.toRemote(available: true);
    await ref.read(playerCoreProvider).valueOrNull?.engine.songInfoChanged(songId, title: song.title, artist: song.artist, album: song.album);
  }
  if (e.writeToFile) {
    final path = row?.filePath;
    if (path != null) {
      e.fileNote = TagWriter.message(const TagWriter().write(path,
          title: e.title.trim(),
          artist: e.artist.trim().isEmpty ? 'Unknown artist' : e.artist.trim(),
          album: e.album.trim().isEmpty ? 'Unknown album' : e.album.trim(),
          trackNumber: e.trackNumber));
    }
    // The cover goes into every file it is now the picture of.
    final cover = e.cover;
    final art = row?.albumArtPath;
    if (cover != null && art != null) {
      final results = <TagWriteResult>[];
      for (final file in await library.filesShowingArt(art)) {
        results.add(const TagWriter().writeCover(file, cover.bytes));
        await Future<void>.delayed(Duration.zero); // the screen keeps moving
      }
      e.fileNote = '${e.fileNote ?? 'Saved'}. ${TagWriter.coverMessage(results)}';
    }
  }
  return true;
}

/// *Edit info* for the song [songId]: asks, saves and says how it went. True if something was saved.
Future<bool> editSongInfo(BuildContext context, int songId) async {
  final ref = _container(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final row = await ref.read(libraryRepositoryProvider).songById(songId);
  if (row == null || !context.mounted) {
    _say(messenger, 'That song is not in the library.');
    return false;
  }
  final RemoteSong song = row.toRemote(available: true);
  final edit = await showSongInfoDialog(context, song,
      canWriteFile: true, lookup: ref.read(songLookupProvider), pickCover: ref.read(coverPickerProvider), location: row.filePath);
  if (edit == null) return false;
  try {
    if (!await saveSongInfo(ref, songId, edit)) {
      _say(messenger, 'It could not be saved. The title cannot be empty.');
      return false;
    }
  } catch (_) {
    _say(messenger, 'It could not be saved.');
    return false;
  }
  _say(messenger, edit.fileNote ?? 'Saved');
  return true;
}

Future<void> markAsAudiobook(BuildContext context, int songId, bool audiobook) async {
  final ref = _container(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final core = await ref.read(playerCoreProvider.future);
  await core.audiobooks?.mark([songId], audiobook);
  _say(messenger, audiobook ? 'Marked as an audiobook' : 'Marked as music');
}

Future<void> removeFromLibrary(BuildContext context, int songId) async {
  final ref = _container(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final service = await ref.read(importServiceProvider.future);
  await service.removeSong(songId);
  _say(messenger, 'Removed from library');
}

/// The library opened at [target] from search, with the same song menu as the library tab.
class OwnLibraryPage extends ConsumerWidget {
  const OwnLibraryPage({super.key, required this.source, required this.target, required this.size});

  final MusicSource source;
  final LibraryTarget target;
  final SongListSize size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final container = ProviderScope.containerOf(context, listen: false);
    return MusicBrowser(
      source: source,
      size: size,
      initialTarget: target,
      onRemoveSong: (song) async => (await ref.read(importServiceProvider.future)).removeSong(song.id),
      canWriteTags: true,
      onEditSong: (song, e) => saveSongInfo(container, song.id, e),
      onEditSongs: (context, ids) => editSelectedSongs(context, ref, ids),
      songLookup: ref.read(songLookupProvider),
      pickCover: ref.read(coverPickerProvider),
      locationOf: (id) async => (await ref.read(libraryRepositoryProvider).songById(id))?.filePath,
      onUploadToCloud: (context, ids) => uploadSongsToCloud(context, ref, ids),
      onSetAudiobook: (ids, book) async => (await ref.read(playerCoreProvider.future)).audiobooks?.mark(ids, book),
    );
  }
}
