/// The MP3s guests can put on at a party (the guest page's MP3s tab): the files in RemoteTunes/MP3s (folders inside too) on any
/// device, and on a phone or tablet the songs of the player's library as well. They play in their turn with the karaoke
/// background and their timed words, and none of the karaoke things (no score, no timer, no melody).
///
/// In the queue a file is its own path; a library song is `mp3:` and its number in the library (as the Karaoke list has it).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show pow;

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/protocol/library_models.dart' show RemoteLyrics;
import '../library/loudness_meter.dart' show gainForLoudness;
import '../tv/tv_copy.dart' show remoteTunesRoot;
import '../tv/tv_log.dart' show logProblem;
import 'lyric_stage.dart' show StageLine;
import 'melody_memory.dart' show evenLoudness;
import 'party_server.dart' show PartySong;
import 'song_kinds.dart' show LibrarySong, OtherSong;
import 'stage_lyrics.dart' show stageLinesOf;

/// The folder of the MP3s, as it is in the MEGA folder too (the `MP3s` kind of the extras).
const partyMp3Kind = 'MP3s';
const partyMp3Folder = '$remoteTunesRoot/$partyMp3Kind';

/// The sound files that count as MP3s.
const partyMp3Extensions = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav'};

String _extOf(String path) {
  final tail = path.split(RegExp(r'[\\/]')).last;
  final dot = tail.lastIndexOf('.');
  return dot < 0 ? '' : tail.substring(dot + 1).toLowerCase();
}

/// An MP3 of the party (a file of one, or a song of the library), not a karaoke song.
bool isPartyMp3(String path) => path.startsWith('mp3:') || partyMp3Extensions.contains(_extOf(path));

/// The library's number of the song at [path] (null: a file).
int? partyMp3LibraryId(String path) => OtherSong.musicOf(path);

/// The title and the artist of a file by its name: "Artist - Title.mp3" (only the title when there is no " - ").
({String title, String artist}) partyMp3NameOf(String path) {
  final tail = path.split(RegExp(r'[\\/]')).last;
  final dot = tail.lastIndexOf('.');
  final name = (dot > 0 ? tail.substring(0, dot) : tail).replaceAll('_', ' ').trim();
  final dash = name.indexOf(' - ');
  if (dash <= 0) return (title: name, artist: '');
  return (title: name.substring(dash + 3).trim(), artist: name.substring(0, dash).trim());
}

/// The sound files under [folder] and the folders in it, sorted by their path (none when it is not there).
List<PartySong> partyMp3FilesIn(String folder) {
  final found = <PartySong>[];
  try {
    final dir = Directory(folder);
    if (!dir.existsSync()) return found;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File || e.path.endsWith('.part') || !partyMp3Extensions.contains(_extOf(e.path))) continue;
      final n = partyMp3NameOf(e.path);
      found.add(PartySong(number: 0, title: n.title, artist: n.artist, path: e.path));
    }
  } catch (_) {}
  found.sort((a, b) => a.path.compareTo(b.path));
  return found;
}

/// The party's MP3s: found by their path, and searched by the words of their title and artist.
class PartyMp3s {
  PartyMp3s(List<PartySong> songs) : songs = List.unmodifiable(songs) {
    for (final s in this.songs) {
      _byPath[s.path] = s;
    }
  }

  /// None: the MP3s tab is not shown.
  static final none = PartyMp3s(const []);

  /// The files of [folder], then the [library]'s songs that are not the same song again (by artist and title).
  factory PartyMp3s.of({String folder = partyMp3Folder, List<LibrarySong> library = const []}) {
    final files = partyMp3FilesIn(folder);
    String same(String title, String artist) => '${artist.trim().toLowerCase()}|${title.trim().toLowerCase()}';
    final seen = {for (final f in files) same(f.title, f.artist)};
    return PartyMp3s([
      ...files,
      for (final s in library)
        if (seen.add(same(s.title, s.artist))) PartySong(number: 0, title: s.title, artist: s.artist, path: OtherSong.musicKey(s.id)),
    ]);
  }

  final List<PartySong> songs;
  final _byPath = <String, PartySong>{};

  bool get isEmpty => songs.isEmpty;

  PartySong? known(String path) => _byPath[path];

  /// The songs with every word of [words] in their title or artist, by title (at most [limit]); none for no words.
  List<PartySong> search(String words, int limit) {
    final w = words.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return const [];
    return _byTitle([for (final s in songs) if (w.every('${s.title} ${s.artist}'.toLowerCase().contains)) s], limit);
  }

  /// The first [limit] by title (what the MP3s tab shows before anything is typed).
  List<PartySong> first(int limit) => _byTitle([...songs], limit);

  static List<PartySong> _byTitle(List<PartySong> found, int limit) {
    found.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return found.take(limit).toList();
  }
}

/// How a TV names the MP3s it has: the file's name and its size (a copy of the same name and size is the same song).
String partyMp3Key(String name, int size) => '${name.toLowerCase()}|$size';

/// Where an MP3 plays from, as the guests' page marks it: the TV's own copy, a Library song, or a file of the phone (sent to
/// the TV over Wi-Fi when there is one).
enum Mp3Source { tv, library, phone }

/// What the party needs to play an MP3: its file, and its timed words (none when they have no times: they are not shown).
class PartyMp3Play {
  PartyMp3Play({required this.list, this.libraryFile, this.libraryWords, this.libraryGain, this.findWords, this.measure, this.onTvAlways = false});

  /// The TV's own party: every MP3 is on the TV.
  final bool onTvAlways;

  /// What the linked TV has (see [partyMp3Key]; null: no TV, or it has not said), and how to ask it (set by the stage).
  Set<String>? Function()? tvHas;

  /// Asks the linked TV; false when there is none.
  bool Function()? askTv;
  DateTime _askedTv = DateTime.fromMillisecondsSinceEpoch(0);
  final _sizes = <String, int>{};

  /// Asks the linked TV again what it has (at most every half minute: it may have got new files).
  void refreshTv({DateTime? now}) {
    final at = now ?? DateTime.now();
    if (askTv == null || at.difference(_askedTv) < const Duration(seconds: 30)) return;
    if (askTv!()) _askedTv = at;
  }

  /// Where [path] plays from.
  Mp3Source sourceOf(String path) {
    if (onTvAlways) return Mp3Source.tv;
    if (partyMp3LibraryId(path) != null) return Mp3Source.library;
    final has = tvHas?.call();
    if (has != null && has.isNotEmpty) {
      final size = _sizes[path] ??= () {
        try {
          return File(path).lengthSync();
        } catch (_) {
          return -1;
        }
      }();
      if (has.contains(partyMp3Key(path.split(RegExp(r'[\\/]')).last, size))) return Mp3Source.tv;
    }
    return Mp3Source.phone;
  }

  /// The party's MP3s (read when the party opens).
  final PartyMp3s Function() list;

  /// A library song's file and words (a phone or tablet; null on the TV).
  final Future<File?> Function(int id)? libraryFile;
  final Future<RemoteLyrics> Function(int id)? libraryWords;

  /// The words of a file, looked up by its title and artist (kept, so each is looked up once).
  final Future<RemoteLyrics> Function(String title, String artist)? findWords;

  /// A Library song's Replay Gain in dB, from its tag or the Library's own measuring (null: it has none).
  final Future<double?> Function(int id)? libraryGain;

  /// How loud a file is, in LUFS (the Library's meter; null: cannot be measured here).
  final Future<double?> Function(String path)? measure;

  static const _gainsKey = 'party_mp3_gains';
  final _even = <String, Future<double>>{};
  Future<void> _measuring = Future<void>.value();

  /// How loud [path] plays, with Karaoke's even loudness on: 1 as it is, less for a song louder than usual (never more).
  /// A file is measured once and kept by its name, size and time, so another party does not measure it again.
  Future<double> evenOf(String path) async {
    if (!await evenLoudness()) return 1;
    return _even[path] ??= _gainOf(path).catchError((Object e) {
      logProblem('party mp3: the loudness of $path', e);
      return 1.0;
    });
  }

  static double _volume(double? db) => db == null || db >= 0 ? 1.0 : pow(10, db / 20).toDouble();

  Future<double> _gainOf(String path) async {
    if (partyMp3LibraryId(path) case final id?) {
      if (await libraryGain?.call(id) case final db?) return _volume(db);
    }
    final file = await fileOf(path);
    final meter = measure;
    if (file == null || meter == null) return 1;
    final stat = await File(file).stat();
    final key = '$file|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
    final kept = await _kept();
    if (kept.containsKey(key)) return _volume((kept[key] as num?)?.toDouble());
    // One file at a time: measuring decodes the whole song.
    final done = Completer<double?>();
    _measuring = _measuring.then((_) async {
      try {
        final lufs = await meter(file);
        done.complete(lufs == null || lufs.isNaN || lufs.isInfinite ? null : gainForLoudness(lufs));
      } catch (e) {
        done.completeError(e);
      }
    });
    final db = await done.future;
    final now = await _kept()
      ..[key] = db;
    // (The oldest go when there are very many.)
    while (now.length > 3000) {
      now.remove(now.keys.first);
    }
    try {
      await (await SharedPreferences.getInstance()).setString(_gainsKey, jsonEncode(now));
    } catch (_) {}
    return _volume(db);
  }

  static Future<Map<String, Object?>> _kept() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(_gainsKey);
      return text == null ? {} : Map<String, Object?>.from(jsonDecode(text) as Map);
    } catch (_) {
      return {};
    }
  }

  PartySong? known(String path) => list().known(path);

  /// The file to play for [path] (null: it is not there any more).
  Future<String?> fileOf(String path) async {
    try {
      if (partyMp3LibraryId(path) case final id?) return (await libraryFile?.call(id))?.path;
      return await File(path).exists() ? path : null;
    } catch (e) {
      logProblem('party mp3: finding $path', e);
      return null;
    }
  }

  /// The timed words of [song] (its file at [file]): a .lrc of the same name beside it first, then the library's or those
  /// looked up.
  Future<List<StageLine>> wordsOf(PartySong song, String file) async {
    try {
      final dot = file.lastIndexOf('.');
      final lrc = File('${dot > 0 ? file.substring(0, dot) : file}.lrc');
      RemoteLyrics? found;
      if (await lrc.exists()) found = RemoteLyrics(found: true, synced: await lrc.readAsString());
      if (found == null || found.synced.trim().isEmpty) {
        final id = partyMp3LibraryId(song.path);
        found = id != null ? await libraryWords?.call(id) : await findWords?.call(song.title, song.artist);
      }
      if (found == null) return const [];
      final lines = stageLinesOf(found, 0);
      return lines.timed ? lines.lines : const [];
    } catch (e) {
      logProblem('party mp3: the words of ${song.title}', e);
      return const [];
    }
  }
}
