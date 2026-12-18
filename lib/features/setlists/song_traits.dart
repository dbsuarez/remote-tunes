/// What the karaoke setlists learn from each song's file, once: how fast and long it is, whether its words mark the parts of a
/// duet, and how high and wide its melody goes (for Birit). Kept on the phone and read again only when the file changes, so the
/// Duets and Birit lists open at once after the first time. And the owner's own corrections ("Not a duet", "Put in Birit").
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/midi_file.dart';
import '../karaoke/song_pack.dart';

/// What one song's file says.
class SongTraits {
  const SongTraits({required this.bpm, required this.seconds, this.duetMarks = false, this.top, this.low, this.highSeconds = 0});

  /// Beats a minute at its start, and how long it is.
  final double bpm;
  final int seconds;

  /// The words mark whose line it is ("M:", "F:", "Both:", "(Duet)"...).
  final bool duetMarks;

  /// The highest note of the melody that is held a moment, and its low end (MIDI note numbers; null: no melody found).
  final int? top;
  final int? low;

  /// How long the melody holds long notes near its top (seconds): the big notes of a birit song.
  final double highSeconds;

  /// How hard the song is to sing, to rank the songs by (null: no melody found). Only the order counts.
  double? get power {
    final t = top, l = low;
    if (t == null || l == null) return null;
    return t + 0.5 * (t - l) + 0.5 * min(highSeconds, 30);
  }

  Map<String, Object> toJson() => {'b': bpm, 's': seconds, if (duetMarks) 'd': 1, 't': ?top, 'l': ?low, if (highSeconds > 0) 'h': highSeconds};

  static SongTraits? fromJson(Object? j) {
    if (j is! Map || j['b'] is! num || j['s'] is! num) return null;
    return SongTraits(
      bpm: (j['b'] as num).toDouble(),
      seconds: (j['s'] as num).toInt(),
      duetMarks: j['d'] == 1,
      top: (j['t'] as num?)?.toInt(),
      low: (j['l'] as num?)?.toInt(),
      highSeconds: (j['h'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// The traits of a MIDI or KAR file (null: it cannot be read).
SongTraits? traitsOf(Uint8List bytes) {
  try {
    final m = MidiFile.parse(bytes);
    final us = m.tempos.isEmpty ? 500000 : m.tempos.first.$2;
    final seconds = m.secondsAt(m.lastNoteTick > 0 ? m.lastNoteTick : m.totalTicks).round();
    final notes = m.melody.channels.isEmpty ? const <(int, int, int)>[] : melodyNotes(bytes, m.melody.channels);
    final lines = [for (final l in m.lines) l.text];
    if (notes.isEmpty) return SongTraits(bpm: 60e6 / us, seconds: seconds, duetMarks: hasDuetMarks(lines));
    // How long each note is held (seconds).
    final held = [for (final (from, to, pitch) in notes) (pitch, m.secondsAt(to) - m.secondsAt(from))];
    // The top: the highest note held 0.35 s or more (a quick grace note does not count); else the highest.
    final heldOnes = [for (final (p, s) in held) if (s >= 0.35) p];
    final top = heldOnes.isEmpty ? held.map((h) => h.$1).reduce(max) : heldOnes.reduce(max);
    // The low end: the note below which only a twentieth of the singing is.
    final byPitch = [...held]..sort((a, b) => a.$1.compareTo(b.$1));
    final total = held.fold(0.0, (n, h) => n + h.$2);
    var sum = 0.0, low = byPitch.first.$1;
    for (final (p, s) in byPitch) {
      sum += s;
      if (sum >= total * 0.05) {
        low = p;
        break;
      }
    }
    final high = held.fold(0.0, (n, h) => h.$1 >= top - 3 && h.$2 >= 0.6 ? n + h.$2 : n);
    return SongTraits(bpm: 60e6 / us, seconds: seconds, duetMarks: hasDuetMarks(lines), top: top, low: low, highSeconds: (high * 10).round() / 10);
  } catch (_) {
    return null;
  }
}

/// The notes of [channels]: (start tick, end tick, note number), in no set order.
List<(int, int, int)> melodyNotes(Uint8List bytes, Set<int> channels) {
  final out = <(int, int, int)>[];
  final data = ByteData.sublistView(bytes);
  if (bytes.length < 14) return out;
  final tracks = data.getUint16(10);
  var at = 8 + data.getUint32(4);
  for (var t = 0; t < tracks && at + 8 <= bytes.length; t++) {
    if (String.fromCharCodes(bytes.sublist(at, at + 4)) != 'MTrk') break;
    var i = at + 8;
    final end = min(i + data.getUint32(at + 4), bytes.length);
    at = i + data.getUint32(at + 4);
    var tick = 0, running = 0;
    final on = <int, int>{}; // (channel << 8 | note) -> start tick
    int? variable() {
      var v = 0;
      for (var n = 0; n < 4; n++) {
        if (i >= end) return null;
        final c = bytes[i++];
        v = (v << 7) | (c & 0x7f);
        if (c & 0x80 == 0) return v;
      }
      return v;
    }

    while (i < end) {
      final delta = variable();
      if (delta == null || i >= end) break;
      tick += delta;
      var status = bytes[i];
      if (status == 0xFF) {
        i += 2;
        final len = variable();
        if (len == null) break;
        i += len;
        continue;
      }
      if (status == 0xF0 || status == 0xF7) {
        i += 1;
        final len = variable();
        if (len == null) break;
        i += len;
        continue;
      }
      if (status & 0x80 != 0) {
        running = status;
        i += 1;
      } else {
        status = running;
        if (status == 0) break;
      }
      final kind = status & 0xF0;
      final size = (kind == 0xC0 || kind == 0xD0) ? 1 : 2;
      if (i + size > end) break;
      final channel = status & 0x0F;
      if ((kind == 0x90 || kind == 0x80) && channels.contains(channel)) {
        final key = channel << 8 | bytes[i];
        final start = on.remove(key);
        if (start != null && tick > start) out.add((start, tick, bytes[i]));
        if (kind == 0x90 && bytes[i + 1] > 0) on[key] = tick;
      }
      i += size;
    }
  }
  return out;
}

/// A man's part and a woman's, or "Duet" / "Both", marked at the start of the lines.
final _mark = RegExp(r'^\s*[\(\[]?\s*(m|f|male|female|man|woman|boy|girl|him|her|lalaki|babae|both|all|duet|sabay)\s*[:\)\]\-]', caseSensitive: false);

/// Whether the words mark the parts of a duet: a man's and a woman's line, or "Duet", or "Both" with another part.
bool hasDuetMarks(List<String> lines) {
  final parts = <String>{};
  for (final l in lines) {
    final m = _mark.firstMatch(l);
    if (m == null) continue;
    final w = m[1]!.toLowerCase();
    parts.add(switch (w) {
      'm' || 'male' || 'man' || 'boy' || 'him' || 'lalaki' => 'm',
      'f' || 'female' || 'woman' || 'girl' || 'her' || 'babae' => 'f',
      'duet' => 'duet',
      _ => 'both',
    });
  }
  return parts.contains('duet') || (parts.contains('m') && parts.contains('f')) || (parts.contains('both') && parts.length >= 2);
}

/// Bands whose names read like two singers.
const _bands = ['earth, wind', 'crosby, stills', 'mumford', 'florence', 'hootie', 'kc and', 'kool & the', 'kool and the', 'sly &', 'marky mark', 'hall & oates', 'hall and oates'];

/// Whether the title or the artist says it is sung by two: "Duet" in the title, or two names ("Peabo Bryson & Regina Belle",
/// "... feat. ...", "... with ...", "... / ..."), but not a band ("... & the Blowfish", "Earth, Wind & Fire").
bool duetByName(String title, String artist) {
  if (RegExp(r'\bduet\b', caseSensitive: false).hasMatch(title)) return true;
  final a = ' ${artist.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim()} ';
  if (a.trim().isEmpty || _bands.any(a.contains)) return false;
  final m = RegExp(r' (&|and|\+|/|feat\.?|ft\.?|featuring|with|duet with|x) ').firstMatch(a);
  if (m == null) return false;
  final before = a.substring(0, m.start).trim();
  final after = a.substring(m.end).trim();
  if (before.isEmpty || after.isEmpty) return false;
  if (after.startsWith('the ') || after.startsWith('his ') || after.startsWith('her ')) return false;
  if (RegExp(r'\b(band|orchestra|sons|friends|company|crew|gang|brothers|sisters)\b').hasMatch(after)) return false;
  return true;
}

/// What a song's file is now: when it changes, its traits are read again. A file: its size and time; a song of the pack: the
/// owner's edited copy if there is one, else the pack's name of it.
Future<String> songStamp(String path) async {
  try {
    final n = packNumberOf(path);
    if (n == null) {
      final s = await File(path).stat();
      return 'f${s.size}-${s.modified.millisecondsSinceEpoch}';
    }
    final pack = SongPack.current;
    if (pack?.edited[n] case final own?) {
      final s = await File(own).stat();
      if (s.type != FileSystemEntityType.notFound) return 'e${s.size}-${s.modified.millisecondsSinceEpoch}';
    }
    final song = pack?.byNumber(n);
    return 'p${song?.title}|${song?.artist}';
  } catch (_) {
    return '';
  }
}

/// The traits of the karaoke songs, kept in a file: each song is read once, and again only when it changes.
class TraitStore {
  TraitStore({this.file, this.read = readSongBytes, this.stampOf = songStamp, this.batch = 40});

  /// Where they are kept (null: only while the app runs).
  final File? file;
  final Future<Uint8List> Function(String path) read;
  final Future<String> Function(String path) stampOf;

  /// How many files are read at a time (between two looks at how far it is).
  final int batch;

  /// The one the app uses (in its own folder on the phone).
  static TraitStore? shared;

  static Future<TraitStore> mine() async {
    if (shared case final s?) return s;
    File? file;
    try {
      file = File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}song_traits.json');
    } catch (_) {}
    return shared ??= TraitStore(file: file);
  }

  /// Changed when the way the traits are found changes: all are read again then.
  static const version = 1;

  final _known = <String, (String, SongTraits?)>{};
  Future<void>? _loading;

  Future<void> _load() => _loading ??= () async {
        final f = file;
        if (f == null || !await f.exists()) return;
        try {
          final j = jsonDecode(await f.readAsString());
          if (j is! Map || j['v'] != version || j['songs'] is! Map) return;
          for (final e in (j['songs'] as Map).entries) {
            final v = e.value;
            if (v is Map && v['@'] is String) _known['${e.key}'] = (v['@'] as String, SongTraits.fromJson(v));
          }
        } catch (_) {}
      }();

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({
        'v': version,
        'songs': {for (final e in _known.entries) e.key: {'@': e.value.$1, ...?e.value.$2?.toJson()}},
      }));
    } catch (_) {}
  }

  /// The traits of [paths] (null for one that cannot be read). [progress] says how many have been looked at, of how many.
  /// [stopped]: asked before each batch; true leaves the rest unread (what was read is kept, the next time goes on from there).
  Future<Map<String, SongTraits?>> traitsFor(List<String> paths, {void Function(int done, int of)? progress, bool Function()? stopped}) async {
    await _load();
    final out = <String, SongTraits?>{};
    final todo = <(String, String)>[];
    for (final p in paths) {
      final stamp = await stampOf(p);
      final kept = _known[p];
      if (kept != null && kept.$1 == stamp && stamp.isNotEmpty) {
        out[p] = kept.$2;
      } else {
        todo.add((p, stamp));
      }
    }
    var done = paths.length - todo.length;
    progress?.call(done, paths.length);
    for (var i = 0; i < todo.length; i += batch) {
      if (stopped?.call() ?? false) break;
      final part = todo.sublist(i, min(i + batch, todo.length));
      final bytes = <Uint8List?>[];
      for (final (p, _) in part) {
        try {
          bytes.add(await read(p));
        } catch (_) {
          bytes.add(null);
        }
      }
      final found = await compute(_traitsAll, bytes);
      for (var k = 0; k < part.length; k++) {
        final (p, stamp) = part[k];
        out[p] = found[k];
        if (bytes[k] != null) _known[p] = (stamp, found[k]);
      }
      done += part.length;
      progress?.call(done, paths.length);
      // Kept as it goes: a long first look that is left half way is not all lost.
      if ((i ~/ batch) % 10 == 9) await _save();
    }
    if (todo.isNotEmpty) await _save();
    return out;
  }
}

List<SongTraits?> _traitsAll(List<Uint8List?> files) => [for (final f in files) f == null ? null : traitsOf(f)];

/// The owner's own say: a song put in the Duets or Birit list by hand, or taken out of it. Kept on the phone.
class SongMarks {
  SongMarks._(this.duetYes, this.duetNo, this.biritYes, this.biritNo);

  final Set<String> duetYes, duetNo, biritYes, biritNo;

  static const _keys = ('setlist_duet_yes', 'setlist_duet_no', 'setlist_birit_yes', 'setlist_birit_no');

  static Future<SongMarks> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      Set<String> get(String k) => {...?p.getStringList(k)};
      return SongMarks._(get(_keys.$1), get(_keys.$2), get(_keys.$3), get(_keys.$4));
    } catch (_) {
      return SongMarks._({}, {}, {}, {});
    }
  }

  /// [path] is a duet (or birit) by the owner's say: [yes] puts it in that list, false takes it out.
  Future<void> mark(String path, {required bool birit, required bool yes}) async {
    final (inSet, outSet) = birit ? (biritYes, biritNo) : (duetYes, duetNo);
    (yes ? inSet : outSet).add(path);
    (yes ? outSet : inSet).remove(path);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_keys.$1, [...duetYes]);
      await p.setStringList(_keys.$2, [...duetNo]);
      await p.setStringList(_keys.$3, [...biritYes]);
      await p.setStringList(_keys.$4, [...biritNo]);
    } catch (_) {}
  }

  /// What the owner said of [path] (null: nothing, the app finds it).
  bool? duet(String path) => duetYes.contains(path) ? true : (duetNo.contains(path) ? false : null);
  bool? birit(String path) => biritYes.contains(path) ? true : (biritNo.contains(path) ? false : null);
}
