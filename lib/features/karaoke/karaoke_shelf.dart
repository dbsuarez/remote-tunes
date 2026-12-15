/// The karaoke songs the app knows about, for anything outside the Karaoke screen (the TV asks for them): the song pack's songs and
/// the owner's own numbered files of MyKarMid. The Karaoke screen fills [custom] each time it looks for songs.
library;

import 'dart:io';

import 'edited_songs.dart';
import 'karaoke_intake.dart';
import 'karaoke_library.dart' show songNameOf;
import 'machine_numbers.dart';
import 'pack_capitals.dart';
import 'song_order.dart';
import 'party_server.dart' show PartySong;
import 'song_pack.dart';

/// What a look for songs found: every song file (by name), the owner's numbered ones, why the pack could not be read (null: it
/// could, or there is none), and what is worth saying about the rest.
typedef ShelfLoad = ({List<String> paths, Map<int, String> custom, String? problem, List<String> notes});

/// Reads the places the songs live in, and nowhere else: the song pack in [dataFolder] (with its machine numbers), the small packs
/// of [packsFolder] and the owner's own files in [customFolder] (sorted out first: see [sortMyKarMid]). Fills [SongPack.current],
/// [MachineNumbers.current] and [KaraokeShelf.custom]. The phone's Karaoke screen and a TV's own party both use it.
Future<ShelfLoad> loadKaraokeShelf({required String dataFolder, required String packsFolder, required String customFolder}) async {
  SongPack? pack;
  String? problem;
  final index = File('$dataFolder/$packIndexName');
  if (index.existsSync()) {
    try {
      pack = await SongPack.open(index.path);
    } on SongPackException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'The song pack could not be read.';
    }
  }
  // The owner's small packs are read too (RemoteTunes/MyPacks): their songs join the main pack's.
  final problems = <String>[];
  final clashes = <String, int>{};
  await _breathe();
  final small = await openPacksIn(Directory(packsFolder), problems: problems);
  if (small.isNotEmpty) pack = SongPack.merge([if (pack != null) ('the song pack', pack), ...small], clashes: clashes);
  // The names with a capital letter on each word, as the setting says (only how they show).
  if (pack != null && await packCapitalsOn()) await applyPackCapitals(pack, dataFolder: dataFolder, packsFolder: packsFolder);
  // The owner's changed copies of the pack's songs play instead of them (RemoteTunes/MyKarMid/Edited).
  if (pack != null) await loadEditedSongs(pack, editedDir(customFolder));
  SongPack.current = pack;
  await _breathe();
  MachineNumbers.current = await MachineNumbers.load('$dataFolder/$machineNumbersName');
  final intake = await sortMyKarMid(Directory(customFolder), pack: pack);
  final custom = {for (final f in intake.songs) customNumberOf(f)!: f};
  KaraokeShelf.custom = [for (final e in custom.entries) PartySong(number: e.key, title: songNameOf(e.value), artist: '', path: e.value)];
  await _breathe();
  // Sorted once and kept (see song_order.dart).
  final found = await sortedSongPaths(dataFolder: dataFolder, packsFolder: packsFolder, custom: intake.songs, pack: pack);
  return (
    paths: found,
    custom: custom,
    problem: problem,
    notes: [
      for (final p in problems) 'Pack $p',
      for (final c in clashes.entries) '${c.value} song${c.value == 1 ? '' : 's'} of ${c.key} left out: their numbers are already taken.',
      if (intake.added > 0) '${intake.added} new song${intake.added == 1 ? '' : 's'} numbered in MyKarMid.',
      if (intake.rejected > 0) '${intake.rejected} already in the song pack, moved to MyKarMid/rejected.',
      if (intake.unreadable > 0) '${intake.unreadable} not MIDI files, moved to MyKarMid/rejected.',
    ],
  );
}

/// Lets the screen and the remote have a turn between the long steps (a TV's app runs them where it draws).
Future<void> _breathe() => Future<void>.delayed(Duration.zero);

class KaraokeShelf {
  KaraokeShelf._();

  /// The owner's own songs by number.
  static List<PartySong> custom = const [];

  /// The song of number [n]: the pack's, else the owner's own.
  static PartySong? byNumber(int n) {
    final s = SongPack.current?.byNumber(n);
    if (s != null) return PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path);
    for (final c in custom) {
      if (c.number == n) return c;
    }
    return null;
  }

  /// The songs with all the [words] in their title, artist or number (at most [limit]).
  static List<PartySong> search(String words, int limit) {
    final w = words.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return const [];
    final found = <PartySong>[];
    bool match(String text) => w.every(text.contains);
    final pack = SongPack.current;
    if (pack != null) {
      for (final s in pack.songs) {
        if (match('${s.title} ${s.artist} ${s.number} ${MachineNumbers.current?.labelOf(s.number) ?? ''}'.toLowerCase())) {
          found.add(PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path));
          if (found.length >= limit) return found;
        }
      }
    }
    for (final c in custom) {
      if (match('${c.title} ${c.number}'.toLowerCase())) {
        found.add(c);
        if (found.length >= limit) break;
      }
    }
    return found;
  }

  /// Every song: the same list until the pack, its names or the owner's songs change (the song book sorts it once for that).
  static List<PartySong> songs() {
    final pack = SongPack.current;
    final made = _made;
    if (made != null && identical(made.pack, pack) && made.changes == pack?.changes && identical(made.custom, custom)) return made.songs;
    final songs = List<PartySong>.unmodifiable([
      if (pack != null) for (final s in pack.songs) PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path),
      ...custom,
    ]);
    _made = (pack: pack, changes: pack?.changes, custom: custom, songs: songs);
    return songs;
  }

  static ({SongPack? pack, int? changes, List<PartySong> custom, List<PartySong> songs})? _made;
}
