/// Where the songs of the setlists come from: the music library (its database), and the karaoke songs (the song pack and the
/// owner's MyKarMid, with what the parties sang and the karaoke playlists). Nothing here goes on the network.
library;

import 'song_traits.dart';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../data/database/app_database.dart';
import '../insights/insights_data.dart' show InsightsFilter;
import '../karaoke/karaoke_intake.dart' show myKarMidFolder;
import '../karaoke/karaoke_library.dart' show defaultKaraokeFolder;
import '../karaoke/karaoke_playlists.dart';
import '../karaoke/karaoke_shelf.dart';
import '../karaoke/midi_file.dart';
import '../karaoke/party_history.dart';
import '../karaoke/party_server.dart' show PartySong;
import '../karaoke/song_pack.dart';
import 'setlist_maker.dart';

/// The songs of the music library on this phone (not the audiobooks, not the songs from the network), as the setlists see them.
Future<List<SetlistSong>> librarySetlistSongs(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT id, title, artist, duration_seconds, genre, play_count, skip_count, last_played_at, favorite FROM songs '
        "WHERE file_path IS NOT NULL AND file_path != '' AND ${const InsightsFilter(audiobooks: true).sql}",
        readsFrom: {db.songs},
      )
      .get();
  return [
    for (final r in rows)
      SetlistSong(
        key: r.read<int>('id'),
        title: r.read<String>('title'),
        artist: r.readNullable<String>('artist') ?? '',
        seconds: r.readNullable<int>('duration_seconds'),
        energy: energyOf(genre: r.readNullable<String>('genre'), title: r.read<String>('title')),
        plays: r.read<int>('play_count'),
        skips: r.read<int>('skip_count'),
        lastPlayed: r.readNullable<DateTime>('last_played_at'),
        favorite: r.read<bool>('favorite'),
      ),
  ];
}

/// The karaoke songs there are: the song pack's (opened first if the Karaoke screen has not been yet) and the owner's own.
Future<List<PartySong>> karaokeSongs() async {
  if (SongPack.current == null && KaraokeShelf.custom.isEmpty) {
    try {
      await loadKaraokeShelf(dataFolder: defaultKaraokeFolder, packsFolder: myPacksFolder, customFolder: myKarMidFolder);
    } catch (_) {}
  }
  return [
    for (final s in SongPack.current?.songs ?? const <PackSong>[]) PartySong(number: s.number, title: s.title, artist: s.artist, path: s.path),
    ...KaraokeShelf.custom,
  ];
}

/// The karaoke songs for a Karaoke Night: those sung at parties before (the crowd's favourites: how often, how well, when last)
/// and those in the karaoke playlists, then others by chance up to [most]. How lively each is comes from its tempo, read from the
/// file (away from the screen).
Future<List<SetlistSong>> karaokeSetlistSongs({
  required List<PartySong> songs,
  required List<SungSong> sung,
  Iterable<String> inPlaylists = const [],
  required Random random,
  int most = 120,
  Future<Uint8List> Function(String path) read = readSongBytes,
  TraitStore? store,
}) async {
  final byPath = {for (final s in songs) s.path: s};
  final times = <String, int>{}, best = <String, int>{};
  final last = <String, DateTime>{};
  for (final s in sung) {
    if (!byPath.containsKey(s.path)) continue;
    times[s.path] = (times[s.path] ?? 0) + 1;
    if (s.score != null && s.score! > (best[s.path] ?? -1)) best[s.path] = s.score!;
    final l = last[s.path];
    if (l == null || s.at.isAfter(l)) last[s.path] = s.at;
  }
  final listed = {for (final p in inPlaylists) if (byPath.containsKey(p)) p};
  final chosen = <String>{...times.keys, ...listed};
  if (chosen.length > most) {
    final ranked = chosen.toList()..sort((a, b) => (times[b] ?? 0).compareTo(times[a] ?? 0));
    chosen
      ..clear()
      ..addAll(ranked.take(most));
  }
  final others = [for (final s in songs) if (!chosen.contains(s.path)) s.path]..shuffle(random);
  chosen.addAll(others.take(max(0, most - chosen.length)));

  final paths = chosen.toList();
  final List<({double bpm, int seconds})?> measured;
  if (store != null) {
    // What was read before is kept: only new or changed songs are read.
    final traits = await store.traitsFor(paths);
    measured = [for (final p in paths) if (traits[p] case final t?) (bpm: t.bpm, seconds: t.seconds) else null];
  } else {
    final bytes = <Uint8List?>[];
    for (final p in paths) {
      try {
        bytes.add(await read(p));
      } catch (_) {
        bytes.add(null);
      }
    }
    measured = await compute(_measureAll, bytes);
  }
  return [
    for (var i = 0; i < paths.length; i++)
      if (measured[i] case final m?)
        SetlistSong(
          key: paths[i],
          title: byPath[paths[i]]!.title,
          artist: byPath[paths[i]]!.artist,
          seconds: m.seconds,
          energy: energyOfTempo(m.bpm),
          plays: times[paths[i]] ?? 0,
          lastPlayed: last[paths[i]],
          // A song in a playlist, or one sung well, is one the crowd likes.
          favorite: listed.contains(paths[i]) || (best[paths[i]] ?? 0) >= 85,
        ),
  ];
}

/// Every karaoke song with what its file says (read once, then kept in [store]) and the owner's own say ([marks]): for the Duets
/// and Birit setlists. Birit: the [biritShare] of the songs whose melody is hardest to sing (high, wide, long high notes), of
/// those with a melody of an octave or more. [progress]: how many songs have been looked at, of how many.
Future<List<SetlistSong>> karaokeAllSetlistSongs({
  required List<PartySong> songs,
  required List<SungSong> sung,
  Iterable<String> inPlaylists = const [],
  required TraitStore store,
  required SongMarks marks,
  void Function(int done, int of)? progress,
  bool Function()? stopped,
  double biritShare = 0.15,
}) async {
  final times = <String, int>{}, best = <String, int>{};
  final last = <String, DateTime>{};
  for (final s in sung) {
    times[s.path] = (times[s.path] ?? 0) + 1;
    if (s.score != null && s.score! > (best[s.path] ?? -1)) best[s.path] = s.score!;
    final l = last[s.path];
    if (l == null || s.at.isAfter(l)) last[s.path] = s.at;
  }
  final listed = inPlaylists.toSet();
  final traits = await store.traitsFor([for (final s in songs) s.path], progress: progress, stopped: stopped);
  bool wide(SongTraits t) => t.power != null && t.top! - t.low! >= 12;
  // The hardest [biritShare] by rank (songs as hard as each other do not all get in).
  final ranked = [for (final s in songs) if (traits[s.path] case final t? when wide(t)) (s.path, t.power!)]..sort((a, b) => b.$2.compareTo(a.$2));
  final hardest = {for (final r in ranked.take((ranked.length * biritShare).ceil())) r.$1};
  return [
    for (final s in songs)
      if (traits[s.path] case final t)
        SetlistSong(
          key: s.path,
          title: s.title,
          artist: s.artist,
          seconds: t?.seconds,
          energy: energyOfTempo(t?.bpm),
          plays: times[s.path] ?? 0,
          lastPlayed: last[s.path],
          favorite: listed.contains(s.path) || (best[s.path] ?? 0) >= 85,
          duet: marks.duet(s.path) ?? (duetByName(s.title, s.artist) || (t?.duetMarks ?? false)),
          birit: marks.birit(s.path) ?? hardest.contains(s.path),
          power: t?.power,
        ),
  ];
}

/// How fast (beats a minute, at its start) and how long each file is; null for one that cannot be read.
List<({double bpm, int seconds})?> _measureAll(List<Uint8List?> files) => [for (final f in files) f == null ? null : measureMidi(f)];

/// How fast (beats a minute, at its start) and how long a MIDI file is (null: it cannot be read).
({double bpm, int seconds})? measureMidi(Uint8List bytes) {
  try {
    final m = MidiFile.parse(bytes);
    final us = m.tempos.isEmpty ? 500000 : m.tempos.first.$2;
    return (bpm: 60e6 / us, seconds: m.secondsAt(m.lastNoteTick > 0 ? m.lastNoteTick : m.totalTicks).round());
  } catch (_) {
    return null;
  }
}

/// The songs in the karaoke playlists.
Future<Set<String>> karaokePlaylistSongs(KaraokePlaylists lists) async {
  if (!lists.loaded) await lists.load();
  return {for (final l in lists.lists) ...l.songs};
}
