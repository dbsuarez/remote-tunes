/// Tidying the names of the owner's own songs (RemoteTunes/MyKarMid, "000123 - Title - Artist.kar"): which side of the dash is
/// the artist, capitals, underscores, "(1)" copies. A fix is written into the file (its `@T` title and artist) and its name
/// (the number stays); what the app remembers by the old name (playlists, keys, history) follows. The last clean-up can be undone.
library;

import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_intake.dart' show songKey;
import 'midi_file.dart';

/// A numbered song file and the title and artist written in it (null: none).
class SongFileInfo {
  const SongFileInfo(this.path, {this.tagTitle, this.tagArtist});

  final String path;
  final String? tagTitle;
  final String? tagArtist;
}

/// Why a name reads the way it is proposed.
enum NameWhy {
  /// The song is in the song pack: its title and artist.
  pack,

  /// One side is an artist of the song pack (or written in another file).
  knownArtist,

  /// One side is on the same side of other songs' names too: an artist.
  repeated,

  /// The title and artist written in the file.
  tags,

  /// Only tidied: nothing to decide.
  tidy,

  /// Which side is the artist could not be told: the name is read as it is.
  guess,
}

/// The songs the app knows, to tell a title from an artist: the song pack's.
class KnownSongs {
  KnownSongs(Iterable<({String title, String artist})> songs) {
    for (final s in songs) {
      final a = s.artist.trim();
      if (a.isEmpty) continue;
      _artists.add(songKey(a));
      _pairs[songKey('${s.title} $a')] = s;
      final t = songKey(s.title);
      if (!_byTitle.containsKey(t)) {
        _byTitle[t] = s;
      } else if (_byTitle[t]?.artist != a) {
        _byTitle[t] = null; // more than one artist: none
      }
    }
  }

  final _artists = <String>{};
  final _pairs = <String, ({String title, String artist})>{};
  final _byTitle = <String, ({String title, String artist})?>{};

  bool isArtist(String name) => _artists.contains(songKey(name));

  /// The song whose title and artist are [a] and [b] (either way round).
  ({String title, String artist})? pair(String a, String b) => _pairs[songKey('$a $b')];

  /// The artist of the only song titled [title].
  String? artistOf(String title) => _byTitle[songKey(title)]?.artist;
}

/// What is proposed for one song.
class NameFix {
  const NameFix({required this.path, required this.number, required this.ext, required this.was, required this.title, required this.artist, required this.sure, required this.why});

  final String path;
  final int number;

  /// The extension as the file has it ("kar").
  final String ext;

  /// The song as the list shows it now.
  final String was;
  final String title;
  final String artist;

  /// False when the artist side was guessed.
  final bool sure;
  final NameWhy why;

  /// The new file name: the number, the title, the artist.
  String get fileName => '${number.toString().padLeft(6, '0')} - ${_safe(title)}${artist.isEmpty ? '' : ' - ${_safe(artist)}'}.$ext';

  /// The title and artist the other way round.
  NameFix swapped() => copyWith(title: artist.isEmpty ? title : artist, artist: artist.isEmpty ? '' : title, sure: true);

  NameFix copyWith({String? title, String? artist, bool? sure}) =>
      NameFix(path: path, number: number, ext: ext, was: was, title: title ?? this.title, artist: artist ?? this.artist, sure: sure ?? this.sure, why: why);
}

String _safe(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

String _base(String path) => path.split(RegExp(r'[\\/]')).last;

final _numbered = RegExp(r'^(\d{6}) - (.*)\.([^.]+)$');

/// Underscores, spaces, "( x )", "Title(1)".
String tidyName(String s) {
  var t = s.replaceAll('_', ' ');
  t = t.replaceAll(RegExp(r'\s*\(\d\)\s*$'), '');
  t = t.replaceAllMapped(RegExp(r'\(\s*([^)]*?)\s*\)'), (m) => '(${m[1]})');
  t = t.replaceAllMapped(RegExp(r'([A-Za-z0-9])\('), (m) => '${m[1]} (');
  // "Title- Artist", "Title -Artist".
  t = t.replaceAllMapped(RegExp(r'(\S)-\s+|\s+-(\S)'), (m) => m[1] != null ? '${m[1]} - ' : ' - ${m[2]}');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

final _letter = RegExp(r'[A-Za-z]');

const _small = {'a', 'an', 'the', 'and', 'or', 'nor', 'but', 'of', 'to', 'in', 'on', 'at', 'for', 'by', 'ng', 'sa', 'ang'};

/// A capital letter on each word (not the small ones inside); words all in capitals are lowered first. Letters already capital
/// stay so ("AC/DC", "McCartney").
String capitalise(String s) {
  // Several words in capitals are lowered; one word in capitals is a name written so ("ABBA", "E.T").
  final shouting = s.contains(' ') && s == s.toUpperCase() && s != s.toLowerCase();
  final words = (shouting ? s.toLowerCase() : s).split(' ');
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w.isEmpty) continue;
    if (i > 0 && i < words.length - 1 && _small.contains(w.toLowerCase())) continue;
    final at = w.indexOf(_letter);
    if (at < 0) continue;
    words[i] = '${w.substring(0, at)}${w[at].toUpperCase()}${w.substring(at + 1)}';
  }
  return words.join(' ');
}

/// What to change in [files] (the numbered songs of MyKarMid): only songs whose name or title and artist would change are given.
/// [capitals] puts a capital letter on each word.
List<NameFix> proposeNameFixes(List<SongFileInfo> files, KnownSongs known, {bool capitals = true}) {
  final parsed = <(SongFileInfo, RegExpMatch)>[];
  for (final f in files) {
    final m = _numbered.firstMatch(_base(f.path));
    if (m != null) parsed.add((f, m));
  }
  // Only the song pack tells who is an artist: what other files have written in them is often who made the file.
  final isArtist = known.isArtist;
  // How many songs have each name on each side of the dash.
  final onLeft = <String, int>{};
  final onRight = <String, int>{};
  final sides = <String, (String, String?)>{};
  for (final (f, m) in parsed) {
    final parts = _split(tidyName(m[2]!), isArtist);
    // With more than two parts: the title and the artist are the first two, or the first and a known artist further on; the
    // others (who made the file, mostly) are left out.
    var right = parts.length > 1 ? parts[1] : null;
    if (parts.length > 2 && !isArtist(parts[0]) && !isArtist(parts[1])) {
      right = parts.skip(2).where(isArtist).firstOrNull ?? right;
    }
    final s = (parts[0], right);
    sides[f.path] = s;
    onLeft.update(songKey(s.$1), (n) => n + 1, ifAbsent: () => 1);
    if (s.$2 != null) onRight.update(songKey(s.$2!), (n) => n + 1, ifAbsent: () => 1);
  }

  final out = <NameFix>[];
  for (final (f, m) in parsed) {
    final (left, right) = sides[f.path]!;
    var title = left;
    var artist = right ?? '';
    var why = NameWhy.tidy;
    var sure = true;
    var fromPack = false;
    final tagT = (f.tagTitle ?? '').trim();
    final tagA = (f.tagArtist ?? '').trim();
    if (right == null) {
      final a = known.artistOf(left);
      if (a != null) {
        artist = a;
        why = NameWhy.pack;
      }
    } else if (known.pair(left, right) case final p?) {
      (title, artist) = (p.title, p.artist);
      why = NameWhy.pack;
      fromPack = true;
    } else if (isArtist(left) != isArtist(right)) {
      if (isArtist(left)) (title, artist) = (right, left);
      why = NameWhy.knownArtist;
    } else if (tagT.isNotEmpty && tagA.isNotEmpty && songKey('$tagT $tagA') == songKey('$left $right')) {
      // What is written in the file (often what the name was made from, credits and all: after a known artist).
      final swap = songKey(tagA) == songKey(left) && songKey(tagT) == songKey(right);
      if (swap) (title, artist) = (right, left);
      why = NameWhy.tags;
    } else {
      final lk = songKey(left), rk = songKey(right);
      final lMany = (onLeft[lk] ?? 0) + (onRight[lk] ?? 0) > 1, rMany = (onLeft[rk] ?? 0) + (onRight[rk] ?? 0) > 1;
      if (lMany != rMany) {
        if (lMany) (title, artist) = (right, left);
        why = NameWhy.repeated;
      } else {
        why = NameWhy.guess;
        sure = false;
      }
    }
    if (capitals && !fromPack) {
      title = capitalise(title);
      artist = capitalise(artist);
    }
    final fix = NameFix(path: f.path, number: int.parse(m[1]!), ext: m[3]!, was: m[2]!, title: title, artist: artist, sure: sure, why: why);
    final renamed = fix.fileName != _base(f.path);
    // Title and artist written in the file: when they are wrong, or missing while the artist is known.
    final retag = sure && (tagT.isNotEmpty ? (tagT != title || tagA != artist) : artist.isNotEmpty);
    if (renamed || retag) out.add(fix);
  }
  return out;
}

// Credits that files carry after the song ("Kar by ...", "Seq. by ...", "Words & music ...", "CP000003"): they end the name.
final _creditPart = RegExp(r'^\(?\s*(?:kar|karaoke[ds]?|seq\.?|sequenced|sequence|midi|words|music|lyrics|arr\.?|arranged|transcribed)\b', caseSensitive: false);
final _webPart = RegExp(r'https?:|www\.|\.(?:com|net|org|ph)\b|blogspot|^http', caseSensitive: false);
final _label = RegExp(r'^(?:title|artist|song|singer)\s*:?\s+(?=\S)', caseSensitive: false);
final _placeholder = RegExp(r'^(?:title|artist|author|unknown|untitled)$', caseSensitive: false);
final _karaokeFirst = RegExp(r'^karaoke\s+', caseSensitive: false);
final _byTail = RegExp(r'\s+by\s+.*$', caseSensitive: false);
final _codePart = RegExp(r'^[A-Za-z]{1,4}\d{3,}$');
final _creditTail = RegExp(r'\s+(?:kar|karaoke[ds]?|seq\.?|sequenced)\b.*$', caseSensitive: false);
final _signature = RegExp(r'\s*\bby[A-Z]{3,}.*$');
final _year = RegExp(r'\s*\((?:19|20)\d\d\)');
final _byPrefix = RegExp(r'^(?:sung\s+|performed\s+|as\s+sung\s+)?by\s+', caseSensitive: false);
final _titleByArtist = RegExp(r'^(.+?)\s+by\s+(.+)$', caseSensitive: false);

/// The parts of a name, credits and web sites left out: ["Title", "Artist", ...] ("Title by Artist" too, or "Title-Artist" when
/// one side is a known artist); one part when there is no artist.
List<String> _split(String name, bool Function(String) isArtist) {
  final parts = <String>[];
  for (final raw in name.split(' - ')) {
    var part = raw.replaceAll(_year, '').trim();
    if (parts.isEmpty) part = part.replaceFirst(_karaokeFirst, '');
    if (_creditPart.hasMatch(part) || _codePart.hasMatch(part)) break;
    if (parts.isNotEmpty && _byPrefix.hasMatch(part) && parts.length > 1) break; // "by ..." after the artist: who made the file
    if (_webPart.hasMatch(part)) continue;
    part = part.replaceFirst(_label, '');
    final plain = part.replaceFirst(_byPrefix, '').trim();
    var cut = plain.replaceFirst(_creditTail, '').replaceFirst(_signature, '').trim();
    if (parts.isNotEmpty && !_byPrefix.hasMatch(part)) cut = cut.replaceFirst(_byTail, '').trim();
    if (cut.isNotEmpty && !_placeholder.hasMatch(cut)) parts.add(cut);
    if (cut != plain) break; // the credits began inside this part
  }
  if (parts.isEmpty) return [name];
  if (parts.length > 1) return parts;
  final one = parts.single;
  final by = _titleByArtist.firstMatch(one);
  if (by != null) return [by[1]!.trim(), by[2]!.trim()];
  final dashes = RegExp('-').allMatches(one).toList();
  if (dashes.length == 1) {
    final a = one.substring(0, dashes.first.start).trim(), b = one.substring(dashes.first.end).trim();
    if (a.isNotEmpty && b.isNotEmpty && isArtist(a) != isArtist(b)) return [a, b];
  }
  return [one];
}

/// The title and artist written in each of [paths] (a file that cannot be read: none).
Future<List<SongFileInfo>> readSongFiles(List<String> paths) async {
  final out = <SongFileInfo>[];
  for (var i = 0; i < paths.length; i++) {
    final p = paths[i];
    String? t, a;
    try {
      final f = MidiFile.parse(await File(p).readAsBytes(), fallbackTitle: '');
      t = f.title;
      a = f.artist;
    } catch (_) {}
    out.add(SongFileInfo(p, tagTitle: t, tagArtist: a));
    if (i % 20 == 19) await Future<void>.delayed(Duration.zero);
  }
  return out;
}

/// [name] in the folder of [keep] (written the way [keep] is), with a number when another file has it.
File _free(String name, String keep) {
  final dir = keep.substring(0, keep.length - _base(keep).length);
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var f = File('$dir$name');
  for (var n = 2; f.existsSync() && f.path != keep; n++) {
    f = File('$dir$base ($n)$ext');
  }
  return f;
}

const _manifest = 'manifest.json';

/// Writes [fixes] into their files and names (the old files are kept in [undoDir] for [undoNameFixes]; the clean-up before is
/// forgotten). Gives the paths that changed: old → new.
Future<Map<String, String>> applyNameFixes(List<NameFix> fixes, {required Directory undoDir}) async {
  if (undoDir.existsSync()) undoDir.deleteSync(recursive: true);
  undoDir.createSync(recursive: true);
  final moves = <String, String>{};
  final done = <Map<String, String>>[];
  for (final fix in fixes) {
    final file = File(fix.path);
    try {
      final bytes = await file.readAsBytes();
      final fresh = MidiFile.parse(bytes, fallbackTitle: '').withTags(title: fix.title, artist: fix.artist);
      final backup = File('${undoDir.path}${Platform.pathSeparator}${done.length}.bin');
      await backup.writeAsBytes(bytes, flush: true);
      final target = _free(fix.fileName, file.path);
      await file.writeAsBytes(fresh, flush: true);
      if (target.path != file.path) await file.rename(target.path);
      done.add({'was': file.path, 'now': target.path, 'backup': backup.path});
      if (target.path != file.path) moves[file.path] = target.path;
    } catch (_) {}
  }
  if (done.isEmpty) {
    undoDir.deleteSync(recursive: true);
  } else {
    File('${undoDir.path}${Platform.pathSeparator}$_manifest').writeAsStringSync(jsonEncode(done));
  }
  await repointSavedPaths(moves);
  return moves;
}

/// A numbered song of MyKarMid named after the title and artist written in it (after they were changed by hand); what the app
/// saved follows. Gives the path it has now.
Future<String> nameFileAfterTags(String path) async {
  final m = _numbered.firstMatch(_base(path));
  if (m == null) return path;
  try {
    final f = MidiFile.parse(await File(path).readAsBytes(), fallbackTitle: '');
    if (f.title.trim().isEmpty) return path;
    final fix = NameFix(path: path, number: int.parse(m[1]!), ext: m[3]!, was: m[2]!, title: f.title.trim(), artist: f.artist.trim(), sure: true, why: NameWhy.tags);
    if (fix.fileName == _base(path)) return path;
    final target = _free(fix.fileName, path);
    await File(path).rename(target.path);
    await repointSavedPaths({path: target.path});
    return target.path;
  } catch (_) {
    return path;
  }
}

/// A clean-up can be undone.
bool hasNameUndo(Directory undoDir) => File('${undoDir.path}${Platform.pathSeparator}$_manifest').existsSync();

/// Puts back the files of the last clean-up (their old bytes and names). Gives how many.
Future<int> undoNameFixes(Directory undoDir) async {
  final list = File('${undoDir.path}${Platform.pathSeparator}$_manifest');
  if (!list.existsSync()) return 0;
  final moves = <String, String>{};
  var count = 0;
  try {
    for (final e in (jsonDecode(list.readAsStringSync()) as List).reversed) {
      final was = e['was'] as String, now = e['now'] as String;
      final backup = File(e['backup'] as String);
      final current = File(now);
      if (!current.existsSync() || !backup.existsSync()) continue;
      final back = File(was).existsSync() && was != now ? _free(_base(was), now) : File(was);
      await back.writeAsBytes(await backup.readAsBytes(), flush: true);
      if (back.path != now) {
        await current.delete();
        moves[now] = back.path;
      }
      count++;
    }
  } catch (_) {}
  undoDir.deleteSync(recursive: true);
  await repointSavedPaths(moves);
  return count;
}

/// Everything the app saved that names a file of [moves] (a playlist, a key, the history...) names its new path.
Future<void> repointSavedPaths(Map<String, String> moves) async {
  if (moves.isEmpty) return;
  final prefs = await SharedPreferences.getInstance();
  final quoted = {for (final e in moves.entries) jsonEncode(e.key): jsonEncode(e.value)};
  for (final key in prefs.getKeys().toList()) {
    final v = prefs.get(key);
    if (v is String) {
      var s = moves[v] ?? v;
      if (s == v && s.contains('"')) {
        for (final q in quoted.entries) {
          if (s.contains(q.key)) s = s.replaceAll(q.key, q.value);
        }
      }
      if (s != v) await prefs.setString(key, s);
    } else if (v is List) {
      final items = [for (final x in v) moves[x] ?? x.toString()];
      if (items.indexed.any((e) => e.$2 != v[e.$1])) await prefs.setStringList(key, items);
    }
  }
}
