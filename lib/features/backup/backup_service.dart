import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as pp;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/album_name.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/settings_repository.dart';
import '../library/import_service.dart' show ExclusionStore, MusicFolder, MusicFoldersStore;
import 'backup_models.dart';
import 'backup_prefs.dart';

/// How a song of the backup was found in this phone's library.
enum SongMatch { path, tags, loose, picked, notFound }

/// What a restore did.
class RestoreReport {
  int songsInBackup = 0;
  int byPath = 0;
  int byTags = 0;
  int looseMatches = 0;

  /// Songs the user matched by hand.
  int picked = 0;
  final List<String> notFound = [];

  /// Where each not-found song is in the backup (same order as [notFound]), so one can be
  /// matched by hand.
  final List<int> notFoundIndexes = [];

  int playlistsCreated = 0;
  int playlistsMerged = 0;
  int playlistSongsAdded = 0;
  int favoritesSet = 0;
  int countsRestored = 0;
  int leftOutAdded = 0;
  int lyricsAdded = 0;
  int settingsApplied = 0;

  /// Tube-oke lists and karaoke playlists that were made or got songs.
  int listsRestored = 0;
  int infoRestored = 0;
  int artRestored = 0;
  int artSkipped = 0;
  int historyAdded = 0;
  int booksRestored = 0;
  int bookFoldersAdded = 0;

  /// Audiobook folders of the old phone that are not on this one.
  final List<String> bookFoldersMissing = [];

  int get found => byPath + byTags + looseMatches + picked;
}

/// Makes a backup of what is in the library besides the music itself, and puts one
/// back, possibly on another phone.
///
/// A song is not found by its database number (that differs on every phone) but by
/// where it was below the music root, and failing that by its title, artist,
/// album and length.
class BackupService {
  BackupService({
    required this.db,
    required this.settings,
    required this.exclusions,
    required this.copiedSongsDir,
    this.artDir = '',
    this.folders,
    this.prefs,
  });

  /// The remembered folders (for the audiobook folders). Null: they are not in the backup.
  final MusicFoldersStore? folders;

  /// The small settings store, with the Tube-oke lists and the karaoke's own things. Null: they are not in the backup.
  final Future<SharedPreferences> Function()? prefs;

  final AppDatabase db;
  final SettingsRepository settings;
  final ExclusionStore exclusions;

  /// Songs added with "Add songs" are copies kept here: they have no usable path.
  final String copiedSongsDir;

  /// Where cover pictures are kept (restored covers are written here).
  final String artDir;

  static final _p = pp.posix;

  /// The settings that make sense on another phone, with its name and the online relay switch.
  /// Secrets, pairing and the like are not here and are never read back.
  static const _settingKeys = {
    SettingKeys.defaultVolume,
    SettingKeys.repeatMode,
    SettingKeys.shuffleEnabled,
    SettingKeys.songListSize,
    SettingKeys.hapticsEnabled,
    SettingKeys.accentFromArt,
    SettingKeys.lyricsEnabled,
    SettingKeys.startMode,
    SettingKeys.replayGainMode,
    SettingKeys.crossfadeSeconds,
    SettingKeys.skipSilence,
    SettingKeys.sleepMinutes,
    SettingKeys.sleepFinishSong,
    SettingKeys.sleepMost,
    SettingKeys.swipeNowPlaying,
    SettingKeys.landscapeNowPlaying,
    SettingKeys.coverColours,
    SettingKeys.turnWithPhone,
    SettingKeys.lyricsStage,
    SettingKeys.lyricsStagePortrait,
    SettingKeys.stagePartsUpright,
    SettingKeys.stagePartsSideways,
    SettingKeys.queueSortRewrites,
    // So a phone set up again from its backup is itself again.
    SettingKeys.deviceName,
    SettingKeys.onlineRelayEnabled,
    SettingKeys.skinId,
    SettingKeys.customSkins,
    SettingKeys.queueScrollToCurrent,
    SettingKeys.visualizer,
    SettingKeys.visualizerStyle,
    SettingKeys.visualizerOnCover,
    SettingKeys.visualizerCoverPosition,
    SettingKeys.listLooks,
    SettingKeys.rescanOnOpen,
    SettingKeys.ambienceName,
    SettingKeys.youTubeName,
    SettingKeys.playHistory,
    SettingKeys.rememberAudiobooks,
    SettingKeys.onlineSuggestions,
    'insights.leaveAudiobooks',
    'insights.leaveGenres',
  };

  static bool isBackedUpSetting(String key) => _settingKeys.contains(key) || key.startsWith('eq_');

  // ------------------------------------------------------------------ backup

  /// The folder that holds every song file (the deepest one that does).
  static String commonDir(List<String> paths) {
    if (paths.isEmpty) return '';
    var common = _p.split(_p.dirname(paths.first));
    for (final path in paths.skip(1)) {
      final parts = _p.split(_p.dirname(path));
      var i = 0;
      while (i < common.length && i < parts.length && common[i] == parts[i]) {
        i++;
      }
      common = common.sublist(0, i);
    }
    return common.isEmpty ? '/' : _p.joinAll(common);
  }

  bool _isCopy(String path) =>
      copiedSongsDir.isNotEmpty && (_p.isWithin(copiedSongsDir, path) || pp.isWithin(copiedSongsDir, path));

  /// How many covers a backup would hold, and how big they are.
  Future<({int count, int bytes})> artSummary() async {
    var count = 0;
    var bytes = 0;
    for (final path in await _artFiles()) {
      try {
        bytes += await File(path).length();
        count++;
      } catch (_) {}
    }
    return (count: count, bytes: bytes);
  }

  /// One picture file per album that has one.
  Future<List<String>> _artFiles() async {
    final rows = await db.customSelect(
      'SELECT DISTINCT album_art_path AS p, album FROM songs '
      "WHERE album_art_path IS NOT NULL AND album_art_path != ''",
    ).get();
    return {
      for (final r in rows)
        if (isRealAlbum(r.readNullable<String>('album'))) r.read<String>('p'),
    }.toList();
  }

  /// [activity] is what you did with your music: playlists, favorites, play and skip counts,
  /// edited song info and the left-out list. Off, the backup can hold just lyrics and covers.
  Future<BackupData> create({
    bool lyrics = true,
    bool settings = true,
    bool art = false,
    bool activity = true,
    bool history = true,
  }) async {
    final rows = await db.customSelect(
      'SELECT id, title, artist, album, duration_seconds, file_path, file_size_bytes, favorite, '
      'play_count, skip_count, last_played_at, info_edited, track_number, album_artist, genre, composer, year FROM songs ORDER BY id',
    ).get();
    final inPlaylist = {
      for (final r in await db.customSelect('SELECT DISTINCT song_id FROM playlist_songs').get())
        r.read<int>('song_id'),
    };

    // The songs that are in the play history (their rows are found again by their place or tags).
    final inHistory = history
        ? {
            for (final r in await db.customSelect('SELECT DISTINCT song_id FROM play_events').get())
              r.read<int>('song_id'),
          }
        : const <int>{};

    // The audiobooks (with where each was left): they travel with the activity.
    final bookRows = activity
        ? await db.customSelect('SELECT song_id, position_seconds, finished, speed FROM audiobooks').get()
        : const <QueryRow>[];
    final bookIds = {for (final r in bookRows) r.read<int>('song_id')};

    // Only songs that have something worth keeping: a playlist, a heart, plays or skips.
    final chosen = <QueryRow>[];
    final withActivity = <int>{};
    for (final r in rows) {
      final id = r.read<int>('id');
      final hit = activity &&
          (inPlaylist.contains(id) ||
              r.read<bool>('favorite') ||
              r.read<int>('play_count') > 0 ||
              r.read<int>('skip_count') > 0 ||
              r.read<bool>('info_edited') ||
              r.readNullable<DateTime>('last_played_at') != null);
      if (hit) withActivity.add(id);
      if (hit || inHistory.contains(id) || bookIds.contains(id)) chosen.add(r);
    }

    // The music root: the folder every referenced file is in (copies are not).
    final referenced = [
      for (final r in rows)
        if (r.readNullable<String>('file_path') != null && !_isCopy(r.read<String>('file_path')))
          r.read<String>('file_path'),
    ];
    final root = commonDir(referenced);

    String? relative(String? path) {
      if (path == null || _isCopy(path) || root.isEmpty) return null;
      return _p.isWithin(root, path) ? _p.relative(path, from: root) : null;
    }

    final songs = <BackupSong>[];
    final indexOfDbId = <int, int>{};
    for (final r in chosen) {
      indexOfDbId[r.read<int>('id')] = songs.length;
      songs.add(BackupSong(
        title: r.read<String>('title'),
        artist: r.readNullable<String>('artist') ?? '',
        album: r.readNullable<String>('album') ?? '',
        durationSeconds: r.readNullable<int>('duration_seconds') ?? 0,
        relativePath: relative(r.readNullable<String>('file_path')),
        sizeBytes: r.readNullable<int>('file_size_bytes'),
        // A song that is only here for the play history carries no hearts or counts.
        favorite: withActivity.contains(r.read<int>('id')) && r.read<bool>('favorite'),
        plays: withActivity.contains(r.read<int>('id')) ? r.read<int>('play_count') : 0,
        skips: withActivity.contains(r.read<int>('id')) ? r.read<int>('skip_count') : 0,
        lastPlayed: withActivity.contains(r.read<int>('id')) ? r.readNullable<DateTime>('last_played_at') : null,
        edited: withActivity.contains(r.read<int>('id')) && r.read<bool>('info_edited'),
        trackNumber: r.readNullable<int>('track_number'),
        more: withActivity.contains(r.read<int>('id')) && r.read<bool>('info_edited')
            ? (
                albumArtist: r.readNullable<String>('album_artist'),
                genre: r.readNullable<String>('genre'),
                composer: r.readNullable<String>('composer'),
                year: r.readNullable<int>('year'),
              )
            : null,
      ));
    }

    final books = <BackupBook>[
      for (final r in bookRows)
        if (indexOfDbId[r.read<int>('song_id')] != null)
          BackupBook(
            indexOfDbId[r.read<int>('song_id')]!,
            r.read<int>('position_seconds'),
            finished: r.read<int>('finished') == 1,
            speed: r.readNullable<double>('speed'),
          ),
    ];

    final playLog = <BackupPlay>[];
    if (history) {
      for (final e in await db
          .customSelect('SELECT song_id, started_at, heard_seconds, outcome FROM play_events ORDER BY started_at, id')
          .get()) {
        final idx = indexOfDbId[e.read<int>('song_id')];
        if (idx == null) continue; // the song is no longer in the library
        playLog.add(BackupPlay(idx, e.read<int>('started_at'), e.read<int>('heard_seconds'), e.read<String>('outcome')));
      }
    }

    final playlists = <BackupPlaylist>[];
    for (final pl in activity
        ? await db.customSelect('SELECT id, name FROM playlists ORDER BY id').get()
        : const <QueryRow>[]) {
      final members = await db.customSelect(
        'SELECT song_id FROM playlist_songs WHERE playlist_id = ? ORDER BY position, id',
        variables: [Variable<int>(pl.read<int>('id'))],
      ).get();
      playlists.add(BackupPlaylist(pl.read<String>('name'), [
        for (final m in members)
          if (indexOfDbId[m.read<int>('song_id')] != null) indexOfDbId[m.read<int>('song_id')]!,
      ]));
    }

    final leftRel = <String>[];
    final leftAbs = <String>[];
    for (final path in activity ? await exclusions.load() : const <String>{}) {
      if (root.isNotEmpty && (path == root || _p.isWithin(root, path))) {
        leftRel.add(path == root ? '' : _p.relative(path, from: root));
      } else {
        leftAbs.add(path);
      }
    }
    leftRel.removeWhere((e) => e.isEmpty); // the whole root left out makes no sense elsewhere

    final lyricRows = lyrics
        ? await db.customSelect(
            'SELECT track_key, plain_lyrics, synced_lyrics, instrumental, source '
            'FROM lyrics_cache WHERE found = 1',
          ).get()
        : const <QueryRow>[];

    final values = <String, String>{};
    if (settings) {
      for (final s in await db.select(db.settings).get()) {
        if (isBackedUpSetting(s.key)) values[s.key] = s.value;
      }
    }

    // One cover per album (the picture file is shared by its songs).
    final covers = <BackupArt>[];
    if (art) {
      final seen = <String>{};
      final artRows = await db.customSelect(
        'SELECT artist, album, album_art_path AS p FROM songs '
        "WHERE album_art_path IS NOT NULL AND album_art_path != '' ORDER BY id",
      ).get();
      for (final r in artRows) {
        final artist = r.readNullable<String>('artist') ?? '';
        final album = r.readNullable<String>('album') ?? '';
        final path = r.read<String>('p');
        if (!isRealAlbum(album)) continue; // covers travel per album; these songs have none
        final key = '${backupNorm(artist)}|${backupNorm(album)}';
        if (!seen.add(key)) continue;
        try {
          final bytes = await File(path).readAsBytes();
          if (bytes.isEmpty) continue;
          covers.add(BackupArt(
            artist: artist,
            album: album,
            bytes: bytes,
            ext: path.toLowerCase().endsWith('.png') ? 'png' : 'jpg',
          ));
        } catch (_) {
          // A picture that is gone is just left out.
        }
      }
    }

    return BackupData(
      created: DateTime.now(),
      root: root,
      songs: songs,
      playlists: playlists,
      leftOutRelative: leftRel..sort(),
      leftOutAbsolute: leftAbs..sort(),
      lyrics: [
        for (final l in lyricRows)
          BackupLyric(
            trackKey: l.read<String>('track_key'),
            plain: l.readNullable<String>('plain_lyrics') ?? '',
            synced: l.readNullable<String>('synced_lyrics') ?? '',
            instrumental: l.read<bool>('instrumental'),
            source: l.read<String>('source'),
          ),
      ],
      settings: values,
      prefs: prefs == null || !(activity || settings) ? const {} : readBackupPrefs(await prefs!(), lists: activity, settings: settings),
      art: covers,
      playLog: playLog,
      books: books,
      musicFolders: activity
          ? [
              for (final f in await (folders?.load() ?? Future.value(const <MusicFolder>[])))
                (path: f.path, books: f.audiobooks),
            ]
          : const [],
      bookFolders: activity
          ? [
              for (final f in await (folders?.load() ?? Future.value(const <MusicFolder>[])))
                if (f.audiobooks) f.path,
            ]
          : const [],
    );
  }

  // ------------------------------------------------------- the copied songs

  /// Songs added with "Add songs": copies kept inside the app (a backup cannot bring them back).
  Future<List<({int id, String path, String title, String artist})>> copiedSongs() async {
    if (copiedSongsDir.isEmpty) return const [];
    final rows = await db
        .customSelect('SELECT id, title, artist, file_path FROM songs WHERE file_path IS NOT NULL')
        .get();
    return [
      for (final r in rows)
        if (_isCopy(r.read<String>('file_path')))
          (
            id: r.read<int>('id'),
            path: r.read<String>('file_path'),
            title: r.read<String>('title'),
            artist: r.readNullable<String>('artist') ?? '',
          ),
    ];
  }

  /// Copies the files of the copied songs into [dir], named "Artist - Title.ext" (a number is added
  /// when the name is taken). Returns how many were copied and how many could not be.
  Future<({int copied, int failed})> exportCopies(String dir) async {
    final songs = await copiedSongs();
    await Directory(dir).create(recursive: true);
    var copied = 0;
    var failed = 0;
    String clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    for (final s in songs) {
      try {
        final src = File(s.path);
        if (!await src.exists()) {
          failed++;
          continue;
        }
        final ext = pp.extension(s.path);
        final base = s.artist.isEmpty || s.artist.toLowerCase().startsWith('unknown')
            ? clean(s.title)
            : '${clean(s.artist)} - ${clean(s.title)}';
        var name = '${base.isEmpty ? 'song' : base}$ext';
        var n = 2;
        while (await File(pp.join(dir, name)).exists()) {
          name = '${base.isEmpty ? 'song' : base} ($n)$ext';
          n++;
        }
        await src.copy(pp.join(dir, name));
        copied++;
      } catch (_) {
        failed++;
      }
    }
    return (copied: copied, failed: failed);
  }

  // ----------------------------------------------------------------- restore

  /// Before restoring on a phone set up afresh: takes over what was left out (so scanning does not
  /// bring it in), and gives the backup's folders that are on this phone but not in the library yet,
  /// the audiobook ones first, and how many of its folders are not here. [newRoot] is where the music
  /// root is now.
  Future<({List<({String path, bool books})> toScan, int missing})> prepareFolders(BackupData data,
      {String? newRoot, bool Function(String path)? exists}) async {
    final here = exists ?? (String path) => Directory(path).existsSync();
    await _takeLeftOut(data, newRoot);
    final known = {for (final f in await (folders?.load() ?? Future.value(const <MusicFolder>[]))) f.path};
    String moved(String path) {
      if (newRoot == null || newRoot.isEmpty || data.root.isEmpty) return path;
      if (path == data.root) return newRoot;
      return _p.isWithin(data.root, path) ? _p.join(newRoot, _p.relative(path, from: data.root)) : path;
    }

    final toScan = <({String path, bool books})>[];
    var missing = 0;
    for (final f in data.musicFolders) {
      // The place it was, if it is there; else under the new root.
      final path = here(f.path) ? f.path : moved(f.path);
      if (known.contains(path)) continue;
      if (!here(path)) {
        missing++;
        continue;
      }
      toScan.add((path: path, books: f.books));
    }
    // Audiobooks first, so the music folders know to leave theirs alone.
    toScan.sort((a, b) => a.books == b.books ? 0 : (a.books ? -1 : 1));
    return (toScan: toScan, missing: missing);
  }

  /// Adds the backup's left-out folders and files to this phone's. Returns how many were new.
  Future<int> _takeLeftOut(BackupData data, String? newRoot) async {
    if (data.leftOut == 0) return 0;
    final all = await exclusions.load();
    final before = all.length;
    for (final rel in data.leftOutRelative) {
      final base = (newRoot != null && newRoot.isNotEmpty) ? newRoot : data.root;
      if (base.isEmpty) continue;
      all.add(_p.join(base, rel));
    }
    all.addAll(data.leftOutAbsolute);
    if (all.length != before) await exclusions.save(all);
    return all.length - before;
  }

  /// Finds each song of [data] in this library. [newRoot] is where the music root
  /// is on this phone (null: it is where it was).
  Future<List<({int? id, SongMatch how})>> match(BackupData data, {String? newRoot}) async {
    final rows = await db.customSelect(
      'SELECT id, title, artist, album, duration_seconds, file_path FROM songs',
    ).get();
    final byPath = <String, int>{};
    final byTags = <String, List<int>>{};
    final byTitleArtist = <String, List<int>>{};
    for (final r in rows) {
      final id = r.read<int>('id');
      final path = r.readNullable<String>('file_path');
      if (path != null) byPath[path] = id;
      final song = BackupSong(
        title: r.read<String>('title'),
        artist: r.readNullable<String>('artist') ?? '',
        album: r.readNullable<String>('album') ?? '',
        durationSeconds: r.readNullable<int>('duration_seconds') ?? 0,
      );
      byTags.putIfAbsent(song.keyFor(song.durationSeconds), () => []).add(id);
      byTitleArtist.putIfAbsent(song.titleArtistKey, () => []).add(id);
    }

    final out = <({int? id, SongMatch how})>[];
    for (final s in data.songs) {
      final rel = s.relativePath;
      int? id;
      if (rel != null) {
        if (newRoot != null && newRoot.isNotEmpty) id = byPath[_p.join(newRoot, rel)];
        if (id == null && data.root.isNotEmpty) id = byPath[_p.join(data.root, rel)];
      }
      if (id != null) {
        out.add((id: id, how: SongMatch.path));
        continue;
      }
      // The same song under another name or folder: tags, allowing a second either way.
      for (final d in [s.durationSeconds, s.durationSeconds - 1, s.durationSeconds + 1]) {
        final hit = byTags[s.keyFor(d)];
        if (hit != null && hit.isNotEmpty) {
          id = hit.first;
          break;
        }
      }
      if (id != null) {
        out.add((id: id, how: SongMatch.tags));
        continue;
      }
      // Last: the title and artist, only when exactly one song has them.
      final loose = byTitleArtist[s.titleArtistKey];
      if (loose != null && loose.length == 1) {
        out.add((id: loose.first, how: SongMatch.loose));
        continue;
      }
      out.add((id: null, how: SongMatch.notFound));
    }
    return out;
  }

  /// Puts [data] into this library. It only adds and merges: nothing is removed, a
  /// playlist with the same name gets the missing songs, counts keep the larger number.
  Future<RestoreReport> restore(
    BackupData data, {
    String? newRoot,
    bool includeLyrics = true,
    bool includeSettings = true,
    bool includeArt = true,
    bool includeHistory = true,
    Map<int, int> picks = const {},
  }) async {
    // All of it or none of it: a restore that breaks off half-way leaves the library as it was.
    final report = await db.transaction(() => _restore(data, newRoot, includeLyrics, includeSettings, includeArt, includeHistory, picks));
    if (prefs != null && data.prefs.isNotEmpty) {
      final r = await restoreBackupPrefs(await prefs!(), data.prefs, settings: includeSettings);
      report.listsRestored = r.lists;
      report.settingsApplied += r.settings;
    }
    return report;
  }

  Future<RestoreReport> _restore(
    BackupData data,
    String? newRoot,
    bool includeLyrics,
    bool includeSettings,
    bool includeArt,
    bool includeHistory,
    Map<int, int> picks,
  ) async {
    final report = RestoreReport()..songsInBackup = data.songs.length;
    final matches = await match(data, newRoot: newRoot);
    // Songs matched by hand (backup index -> library song id) stand in for the ones not found.
    for (final e in picks.entries) {
      if (e.key >= 0 && e.key < matches.length && matches[e.key].id == null) {
        matches[e.key] = (id: e.value, how: SongMatch.picked);
      }
    }
    final idOf = <int, int?>{};
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      idOf[i] = m.id;
      switch (m.how) {
        case SongMatch.path:
          report.byPath++;
        case SongMatch.tags:
          report.byTags++;
        case SongMatch.loose:
          report.looseMatches++;
        case SongMatch.picked:
          report.picked++;
        case SongMatch.notFound:
          final s = data.songs[i];
          report.notFound.add(s.artist.isEmpty ? s.title : '${s.title} (${s.artist})');
          report.notFoundIndexes.add(i);
      }
    }

    // Song info edited by hand on the old phone: only for songs found by their place
    // (found by their tags they already have it).
    for (var i = 0; i < data.songs.length; i++) {
      final id = idOf[i];
      final s = data.songs[i];
      if (id == null || !s.edited || matches[i].how != SongMatch.path) continue;
      final changed = await db.customUpdate(
        'UPDATE songs SET title = ?, artist = ?, album = ?, track_number = ?, info_edited = 1 '
        'WHERE id = ? AND (title != ? OR IFNULL(artist, \'\') != ? OR IFNULL(album, \'\') != ? '
        'OR IFNULL(track_number, -1) != ?)',
        variables: [
          Variable<String>(s.title),
          Variable<String>(s.artist.isEmpty ? 'Unknown artist' : s.artist),
          Variable<String>(s.album.isEmpty ? 'Unknown album' : s.album),
          Variable<int>(s.trackNumber),
          Variable<int>(id),
          Variable<String>(s.title),
          Variable<String>(s.artist.isEmpty ? 'Unknown artist' : s.artist),
          Variable<String>(s.album.isEmpty ? 'Unknown album' : s.album),
          Variable<int>(s.trackNumber ?? -1),
        ],
        updates: {db.songs},
      );
      var also = 0;
      if (s.more case final m?) {
        // IS NOT counts an empty field and a filled one as different.
        also = await db.customUpdate(
          'UPDATE songs SET album_artist = ?1, genre = ?2, composer = ?3, year = ?4, info_edited = 1 WHERE id = ?5 '
          'AND (album_artist IS NOT ?1 OR genre IS NOT ?2 OR composer IS NOT ?3 OR year IS NOT ?4)',
          variables: [
            Variable<String>(m.albumArtist),
            Variable<String>(m.genre),
            Variable<String>(m.composer),
            Variable<int>(m.year),
            Variable<int>(id),
          ],
          updates: {db.songs},
        );
      }
      if (changed + also > 0) report.infoRestored++;
    }

    // Hearts and counts.
    for (var i = 0; i < data.songs.length; i++) {
      final id = idOf[i];
      final s = data.songs[i];
      if (id == null) continue;
      if (s.favorite) {
        report.favoritesSet += await db.customUpdate(
          'UPDATE songs SET favorite = 1 WHERE id = ? AND favorite = 0',
          variables: [Variable<int>(id)],
          updates: {db.songs},
        );
      }
      if (s.plays > 0 || s.skips > 0 || s.lastPlayed != null) {
        final last = s.lastPlayed;
        await db.customUpdate(
          'UPDATE songs SET play_count = MAX(play_count, ?), skip_count = MAX(skip_count, ?), '
          'last_played_at = CASE WHEN ? IS NULL THEN last_played_at '
          'WHEN last_played_at IS NULL OR last_played_at < ? THEN ? ELSE last_played_at END '
          'WHERE id = ?',
          variables: [
            Variable<int>(s.plays),
            Variable<int>(s.skips),
            Variable<DateTime>(last),
            Variable<DateTime>(last),
            Variable<DateTime>(last),
            Variable<int>(id),
          ],
          updates: {db.songs},
        );
        report.countsRestored++;
      }
    }

    // Playlists: made, or merged into one of the same name.
    for (final pl in data.playlists) {
      final ids = <int>[
        for (final i in pl.songIndexes)
          if (idOf[i] != null) idOf[i]!,
      ];
      final existing = await db.customSelect(
        'SELECT id FROM playlists WHERE lower(name) = lower(?) LIMIT 1',
        variables: [Variable<String>(pl.name)],
      ).get();
      int listId;
      if (existing.isEmpty) {
        listId = await db.into(db.playlists).insert(PlaylistsCompanion.insert(name: pl.name));
        report.playlistsCreated++;
      } else {
        listId = existing.first.read<int>('id');
        report.playlistsMerged++;
      }
      final have = {
        for (final r in await db.customSelect(
          'SELECT song_id FROM playlist_songs WHERE playlist_id = ?',
          variables: [Variable<int>(listId)],
        ).get())
          r.read<int>('song_id'),
      };
      final maxRow = await db.customSelect(
        'SELECT COALESCE(MAX(position), -1) AS m FROM playlist_songs WHERE playlist_id = ?',
        variables: [Variable<int>(listId)],
      ).getSingle();
      var pos = maxRow.read<int>('m') + 1;
      for (final songId in ids) {
        if (!have.add(songId)) continue;
        await db.into(db.playlistSongs).insert(
            PlaylistSongsCompanion.insert(playlistId: listId, songId: songId, position: pos++));
        report.playlistSongsAdded++;
      }
    }

    // Left out of the library: put under the new root.
    if (data.leftOut > 0) report.leftOutAdded = await _takeLeftOut(data, newRoot);

    if (includeLyrics) {
      for (final l in data.lyrics) {
        final before = await db.customSelect(
          'SELECT 1 FROM lyrics_cache WHERE track_key = ?',
          variables: [Variable<String>(l.trackKey)],
        ).get();
        if (before.isNotEmpty) continue; // what this phone found itself stays
        await db.into(db.lyricsCache).insert(LyricsCacheCompanion.insert(
              trackKey: l.trackKey,
              found: const Value(true),
              plainLyrics: Value(l.plain.isEmpty ? null : l.plain),
              syncedLyrics: Value(l.synced.isEmpty ? null : l.synced),
              instrumental: Value(l.instrumental),
              source: Value(l.source),
              fetchedAt: DateTime.now(),
            ));
        report.lyricsAdded++;
      }
    }

    if (includeArt && artDir.isNotEmpty) {
      for (final a in data.art) {
        // An older backup may hold a cover for "Unknown album": it belongs to no one song.
        if (!isRealAlbum(a.album)) continue;
        // Only songs of that album that have no picture yet get it.
        final rows = await db.customSelect(
          'SELECT id, album_art_path AS p FROM songs WHERE lower(IFNULL(artist, \'\')) = lower(?) '
          'AND lower(IFNULL(album, \'\')) = lower(?)',
          variables: [Variable<String>(a.artist), Variable<String>(a.album)],
        ).get();
        final needing = [
          for (final r in rows)
            if ((r.readNullable<String>('p') ?? '').isEmpty ||
                !File(r.read<String>('p')).existsSync())
              r.read<int>('id'),
        ];
        if (needing.isEmpty) {
          if (rows.isEmpty) report.artSkipped++;
          continue;
        }
        try {
          await Directory(artDir).create(recursive: true);
          final path = _p.join(artDir, '${const Uuid().v4()}.${a.ext}');
          await File(path).writeAsBytes(a.bytes, flush: true);
          await db.customUpdate(
            'UPDATE songs SET album_art_path = ? WHERE id IN (${needing.join(',')})',
            variables: [Variable<String>(path)],
            updates: {db.songs},
          );
          report.artRestored++;
        } catch (_) {
          report.artSkipped++;
        }
      }
    }

    // Audiobooks: marked again, with their place and speed (a place already kept here stays).
    for (final b in data.books) {
      final id = idOf[b.songIndex];
      if (id == null) continue;
      await db.customUpdate('INSERT OR IGNORE INTO audiobooks (song_id, position_seconds, updated_at) VALUES (?, 0, ?)',
          variables: [Variable<int>(id), Variable<int>(DateTime.now().millisecondsSinceEpoch ~/ 1000)]);
      await db.customUpdate(
        'UPDATE audiobooks SET position_seconds = ?, finished = ? WHERE song_id = ? AND position_seconds = 0 AND finished = 0',
        variables: [Variable<int>(b.positionSeconds), Variable<int>(b.finished ? 1 : 0), Variable<int>(id)],
      );
      if (b.speed != null) {
        await db.customUpdate('UPDATE audiobooks SET speed = ? WHERE song_id = ? AND speed IS NULL',
            variables: [Variable<double>(b.speed!), Variable<int>(id)]);
      }
      report.booksRestored++;
    }

    // Audiobook folders: remembered again where they exist on this phone (add the others yourself).
    final store = folders;
    if (store != null && data.bookFolders.isNotEmpty) {
      final have = await store.load();
      var changed = false;
      for (final path in data.bookFolders) {
        if (have.any((f) => f.path == path)) continue;
        if (!Directory(path).existsSync()) {
          report.bookFoldersMissing.add(path);
          continue;
        }
        have.add(MusicFolder(path: path, audiobooks: true));
        report.bookFoldersAdded++;
        changed = true;
      }
      if (changed) await store.save(have);
    }

    if (includeHistory) {
      // Each play once: a play already in the log (same song, same moment) is not added again.
      for (final e in data.playLog) {
        final id = idOf[e.songIndex];
        if (id == null) continue;
        final have = await db.customSelect(
          'SELECT 1 FROM play_events WHERE song_id = ? AND started_at = ? LIMIT 1',
          variables: [Variable<int>(id), Variable<int>(e.startedAt)],
        ).get();
        if (have.isNotEmpty) continue;
        await db.customInsert(
          'INSERT INTO play_events (song_id, started_at, heard_seconds, outcome) VALUES (?, ?, ?, ?)',
          variables: [
            Variable<int>(id),
            Variable<int>(e.startedAt),
            Variable<int>(e.heardSeconds),
            Variable<String>(e.outcome),
          ],
        );
        report.historyAdded++;
      }
    }

    if (includeSettings) {
      for (final e in data.settings.entries) {
        // Whatever the file says, only the safe ones are ever written.
        if (!isBackedUpSetting(e.key)) continue;
        await settings.writeValue(e.key, e.value);
        report.settingsApplied++;
      }
    }
    return report;
  }
}
