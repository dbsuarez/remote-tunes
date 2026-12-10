import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A backup file that cannot be used, with a sentence to show.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Lower case, one space between words: the same song written two ways matches.
String backupNorm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// A song as the backup remembers it: where it was (relative to the music root) and
/// what it was called, so it can be found again on another phone.
class BackupSong {
  BackupSong({
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    this.relativePath,
    this.sizeBytes,
    this.favorite = false,
    this.plays = 0,
    this.skips = 0,
    this.lastPlayed,
    this.edited = false,
    this.trackNumber,
    this.more,
  });

  final String title;
  final String artist;
  final String album;
  final int durationSeconds;

  /// Path below the music root, with `/` (null: the file was a copy kept inside the app).
  final String? relativePath;
  final int? sizeBytes;
  final bool favorite;
  final int plays;
  final int skips;
  final DateTime? lastPlayed;

  /// The title, artist, album or track number was edited by hand on the old phone.
  final bool edited;
  final int? trackNumber;

  /// Of an edited song: its other details, which editing many songs at once can change (null: a backup from before 1.0.99).
  final ({String? albumArtist, String? genre, String? composer, int? year})? more;

  /// Same title, artist, album (and length to the second) means the same song.
  String keyFor(int duration) =>
      '${backupNorm(title)}|${backupNorm(artist)}|${backupNorm(album)}|$duration';

  String get titleArtistKey => '${backupNorm(title)}|${backupNorm(artist)}';

  Map<String, dynamic> toJson() => {
        't': title,
        'a': artist,
        'al': album,
        'd': durationSeconds,
        if (relativePath != null) 'p': relativePath,
        if (sizeBytes != null) 'sz': sizeBytes,
        if (favorite) 'fav': true,
        if (plays > 0) 'pl': plays,
        if (skips > 0) 'sk': skips,
        if (lastPlayed != null) 'lp': lastPlayed!.millisecondsSinceEpoch ~/ 1000,
        if (edited) 'ed': true,
        if (more case final m?) 'x': {'aa': m.albumArtist, 'g': m.genre, 'c': m.composer, 'y': m.year},
        if (trackNumber != null) 'tn': trackNumber,
      };

  static BackupSong? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['t'];
    if (t is! String || t.trim().isEmpty) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    final lp = j['lp'];
    final x = j['x'];
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    return BackupSong(
      title: t,
      artist: j['a'] is String ? j['a'] as String : '',
      album: j['al'] is String ? j['al'] as String : '',
      durationSeconds: n(j['d']),
      relativePath: j['p'] is String ? j['p'] as String : null,
      sizeBytes: j['sz'] is num ? (j['sz'] as num).toInt() : null,
      favorite: j['fav'] == true,
      plays: n(j['pl']),
      skips: n(j['sk']),
      lastPlayed: lp is num ? DateTime.fromMillisecondsSinceEpoch(lp.toInt() * 1000) : null,
      edited: j['ed'] == true,
      trackNumber: j['tn'] is num ? (j['tn'] as num).toInt() : null,
      more: x is! Map
          ? null
          : (albumArtist: text(x['aa']), genre: text(x['g']), composer: text(x['c']), year: x['y'] is num ? (x['y'] as num).toInt() : null),
    );
  }
}

class BackupPlaylist {
  const BackupPlaylist(this.name, this.songIndexes);

  final String name;

  /// Positions in [BackupData.songs], in the playlist's order.
  final List<int> songIndexes;
}

class BackupLyric {
  const BackupLyric({
    required this.trackKey,
    required this.plain,
    required this.synced,
    required this.instrumental,
    required this.source,
  });

  final String trackKey;
  final String plain;
  final String synced;
  final bool instrumental;
  final String source;
}

/// One play of the play history: which song (a position in [BackupData.songs]), when it started,
/// how many seconds were heard, and how it ended (`finished`, `skipped` or `stopped`).
class BackupPlay {
  const BackupPlay(this.songIndex, this.startedAt, this.heardSeconds, this.outcome);

  final int songIndex;

  /// Seconds since 1970.
  final int startedAt;
  final int heardSeconds;
  final String outcome;
}

/// An audiobook of the backup: which song (a position in [BackupData.songs]), where it was left,
/// whether it was played to its end, and the speed kept for its book.
class BackupBook {
  const BackupBook(this.songIndex, this.positionSeconds, {this.finished = false, this.speed});

  final int songIndex;
  final int positionSeconds;
  final bool finished;
  final double? speed;
}

/// A cover picture: one per album, found again by artist and album.
class BackupArt {
  const BackupArt({required this.artist, required this.album, required this.bytes, this.ext = 'jpg'});

  final String artist;
  final String album;
  final Uint8List bytes;

  /// `jpg` or `png`.
  final String ext;

  String get key => '${backupNorm(artist)}|${backupNorm(album)}';
}

/// Everything a backup file holds. No audio, no secrets.
class BackupData {
  BackupData({
    required this.created,
    this.root = '',
    this.songs = const [],
    this.playlists = const [],
    this.leftOutRelative = const [],
    this.leftOutAbsolute = const [],
    this.lyrics = const [],
    this.settings = const {},
    this.prefs = const {},
    this.art = const [],
    this.playLog = const [],
    this.books = const [],
    this.bookFolders = const [],
    this.musicFolders = const [],
    this.cloudLocked,
  });

  /// The Cloud Library settings locked with the owner's password, if they asked for that
  /// (see cloud_lock.dart). Never unlocked in a file.
  Map<String, dynamic>? cloudLocked;

  /// The folders that were added to the library (music and audiobook ones), to be scanned again.
  final List<({String path, bool books})> musicFolders;

  /// A file larger than this is refused (and is not made).
  static const mostBytes = 500 * 1024 * 1024;

  static const format = 2;
  static const appName = 'RemoteTunes';

  final DateTime created;

  /// The folder the songs' relative paths are below, on the phone it came from.
  final String root;
  final List<BackupSong> songs;
  final List<BackupPlaylist> playlists;

  /// Folders and files left out of the library: below the root, or elsewhere.
  final List<String> leftOutRelative;
  final List<String> leftOutAbsolute;
  final List<BackupLyric> lyrics;
  final Map<String, String> settings;

  /// Lists and settings from the small settings store (see backup_prefs.dart).
  final Map<String, Object> prefs;

  /// Cover pictures (when the backup was made with them).
  final List<BackupArt> art;

  /// The play history (when the backup was made with it).
  final List<BackupPlay> playLog;

  /// The songs that are audiobooks, and where each was left.
  final List<BackupBook> books;

  /// Where the audiobook folders were on the old phone (they are looked for at the same place).
  final List<String> bookFolders;

  int get edited => songs.where((s) => s.edited).length;
  int get favorites => songs.where((s) => s.favorite).length;
  int get withCounts => songs.where((s) => s.plays > 0 || s.skips > 0).length;
  int get leftOut => leftOutRelative.length + leftOutAbsolute.length;

  Map<String, dynamic> toJson() => {
        'app': appName,
        'format': format,
        'created': created.toUtc().toIso8601String(),
        'root': root,
        'songs': [for (final s in songs) s.toJson()],
        'playlists': [
          for (final p in playlists) {'name': p.name, 'songs': p.songIndexes},
        ],
        'leftOutRel': leftOutRelative,
        'leftOutAbs': leftOutAbsolute,
        'lyrics': [
          for (final l in lyrics)
            {
              'k': l.trackKey,
              if (l.plain.isNotEmpty) 'p': l.plain,
              if (l.synced.isNotEmpty) 's': l.synced,
              if (l.instrumental) 'i': true,
              if (l.source.isNotEmpty) 'src': l.source,
            },
        ],
        'settings': settings,
        if (prefs.isNotEmpty) 'prefs': prefs,
        if (bookFolders.isNotEmpty) 'bookFolders': bookFolders,
        if (cloudLocked != null) 'cloudLocked': cloudLocked,
        if (musicFolders.isNotEmpty)
          'folders': [
            for (final f in musicFolders) [f.path, f.books ? 1 : 0],
          ],
        if (books.isNotEmpty)
          'books': [
            for (final b in books) [b.songIndex, b.positionSeconds, b.finished ? 1 : 0, if (b.speed != null) b.speed],
          ],
        if (playLog.isNotEmpty)
          'plays': [
            for (final e in playLog) [e.songIndex, e.startedAt, e.heardSeconds, e.outcome],
          ],
        'art': [
          for (var i = 0; i < art.length; i++)
            {'artist': art[i].artist, 'album': art[i].album, 'f': 'art/$i.${art[i].ext}'},
        ],
      };

  /// The file's bytes: a zip with `backup.json` and the cover pictures.
  Uint8List encode() {
    final archive = Archive();
    final json = utf8.encode(jsonEncode(toJson()));
    archive.addFile(ArchiveFile('backup.json', json.length, json));
    for (var i = 0; i < art.length; i++) {
      archive.addFile(ArchiveFile('art/$i.${art[i].ext}', art[i].bytes.length, art[i].bytes));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Reads a backup file. Throws a [BackupException] with a plain sentence when it is not one.
  static BackupData decode(List<int> bytes) {
    if (bytes.isEmpty) throw const BackupException('That file is empty.');
    if (bytes.length > mostBytes) throw const BackupException('That file is too big to be a backup.');
    final String text;
    final images = <String, Uint8List>{};
    try {
      if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
        // A zip: the JSON and the pictures.
        final archive = ZipDecoder().decodeBytes(bytes);
        List<int>? json;
        for (final f in archive) {
          if (!f.isFile) continue;
          if (f.name == 'backup.json') {
            json = f.content;
          } else if (f.name.startsWith('art/')) {
            images[f.name] = Uint8List.fromList(f.content);
          }
        }
        if (json == null) throw const BackupException('That is not a RemoteTunes backup.');
        text = utf8.decode(json);
      } else {
        final raw = (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b)
            ? gzip.decode(bytes)
            : bytes;
        text = utf8.decode(raw);
      }
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('That is not a RemoteTunes backup.');
    }
    final Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw const BackupException('That is not a RemoteTunes backup.');
    }
    if (j is! Map || j['app'] != appName) {
      throw const BackupException('That is not a RemoteTunes backup.');
    }
    final f = j['format'];
    if (f is! num || f.toInt() > format) {
      throw const BackupException(
          'That backup was made by a newer version of RemoteTunes. Update the app first.');
    }
    final songs = <BackupSong>[];
    // Bad entries are skipped; the position of the others must not move.
    final indexMap = <int, int>{};
    final rawSongs = j['songs'];
    if (rawSongs is List) {
      for (var i = 0; i < rawSongs.length; i++) {
        final s = BackupSong.fromJson(rawSongs[i]);
        if (s != null) {
          indexMap[i] = songs.length;
          songs.add(s);
        }
      }
    }
    final playlists = <BackupPlaylist>[];
    final rawLists = j['playlists'];
    if (rawLists is List) {
      for (final p in rawLists) {
        if (p is! Map || p['name'] is! String || (p['name'] as String).trim().isEmpty) continue;
        final idx = <int>[];
        final rs = p['songs'];
        if (rs is List) {
          for (final i in rs) {
            final m = i is num ? indexMap[i.toInt()] : null;
            if (m != null) idx.add(m);
          }
        }
        playlists.add(BackupPlaylist((p['name'] as String).trim(), idx));
      }
    }
    List<String> strings(Object? v) =>
        v is List ? [for (final e in v) if (e is String && e.isNotEmpty) e] : const [];
    final lyrics = <BackupLyric>[];
    final rawLyrics = j['lyrics'];
    if (rawLyrics is List) {
      for (final l in rawLyrics) {
        if (l is! Map || l['k'] is! String) continue;
        lyrics.add(BackupLyric(
          trackKey: l['k'] as String,
          plain: l['p'] is String ? l['p'] as String : '',
          synced: l['s'] is String ? l['s'] as String : '',
          instrumental: l['i'] == true,
          source: l['src'] is String ? l['src'] as String : '',
        ));
      }
    }
    final settings = <String, String>{};
    final rawSettings = j['settings'];
    if (rawSettings is Map) {
      rawSettings.forEach((k, v) {
        if (k is String && v is String) settings[k] = v;
      });
    }
    final prefs = <String, Object>{};
    if (j['prefs'] case final Map raw) {
      raw.forEach((k, v) {
        if (k is String && (v is String || v is num || v is bool)) prefs[k] = v as Object;
      });
    }
    final playLog = <BackupPlay>[];
    final rawPlays = j['plays'];
    if (rawPlays is List) {
      for (final e in rawPlays) {
        if (e is! List || e.length < 4 || e[0] is! num || e[1] is! num || e[2] is! num || e[3] is! String) {
          continue;
        }
        final idx = indexMap[(e[0] as num).toInt()];
        if (idx == null) continue;
        final how = e[3] as String;
        playLog.add(BackupPlay(
          idx,
          (e[1] as num).toInt(),
          (e[2] as num).toInt().clamp(0, 86400),
          how == 'finished' || how == 'skipped' ? how : 'stopped',
        ));
      }
    }
    final books = <BackupBook>[];
    final rawBooks = j['books'];
    if (rawBooks is List) {
      for (final e in rawBooks) {
        if (e is! List || e.length < 3 || e[0] is! num || e[1] is! num) continue;
        final idx = indexMap[(e[0] as num).toInt()];
        if (idx == null) continue;
        books.add(BackupBook(
          idx,
          (e[1] as num).toInt().clamp(0, 86400 * 7),
          finished: e[2] == 1,
          speed: e.length > 3 && e[3] is num ? ((e[3] as num).toDouble()).clamp(0.5, 2.0) : null,
        ));
      }
    }
    final art = <BackupArt>[];
    final rawArt = j['art'];
    if (rawArt is List) {
      for (final a in rawArt) {
        if (a is! Map || a['f'] is! String) continue;
        final bytes = images[a['f'] as String];
        if (bytes == null || bytes.isEmpty) continue;
        final name = a['f'] as String;
        art.add(BackupArt(
          artist: a['artist'] is String ? a['artist'] as String : '',
          album: a['album'] is String ? a['album'] as String : '',
          bytes: bytes,
          ext: name.toLowerCase().endsWith('.png') ? 'png' : 'jpg',
        ));
      }
    }
    DateTime created;
    try {
      created = DateTime.parse(j['created'] as String).toLocal();
    } catch (_) {
      created = DateTime.fromMillisecondsSinceEpoch(0);
    }
    return BackupData(
      created: created,
      root: j['root'] is String ? j['root'] as String : '',
      songs: songs,
      playlists: playlists,
      leftOutRelative: strings(j['leftOutRel']),
      leftOutAbsolute: strings(j['leftOutAbs']),
      lyrics: lyrics,
      settings: settings,
      prefs: prefs,
      art: art,
      playLog: playLog,
      books: books,
      bookFolders: strings(j['bookFolders']),
      cloudLocked: j['cloudLocked'] is Map ? Map<String, dynamic>.from(j['cloudLocked'] as Map) : null,
      musicFolders: [
        if (j['folders'] is List)
          for (final f in j['folders'] as List)
            if (f is List && f.length >= 2 && f[0] is String && (f[0] as String).isNotEmpty)
              (path: f[0] as String, books: f[1] == 1),
        // An older backup names only the audiobook folders.
        if (j['folders'] is! List)
          for (final path in strings(j['bookFolders'])) (path: path, books: true),
      ],
    );
  }
}
