/// The karaoke songs sorted by name, made once and kept beside the pack ([songOrderName]). Sorting 60,000 names at every start
/// took a TV seconds; a start now reads the order instead. It is made again when anything it came from changes: a pack, the
/// owner's own songs of MyKarMid, an edited song, or the app's way of sorting ([_rules]).
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

import 'karaoke_library.dart' show songNameOf;
import 'song_pack.dart';

/// The file of the songs in order, in the song pack's folder (RemoteTunes/DATA).
const songOrderName = 'song-order.txt';

/// Goes up when the songs are sorted otherwise: the kept order is made again.
const _rules = 1;

const _head = 'RTORDER 1';

/// The paths of [custom] (the owner's own song files) and of [pack]'s songs, by name.
Future<List<String>> sortedSongPaths({required String dataFolder, required String packsFolder, required List<String> custom, required SongPack? pack}) async {
  final all = [...custom, if (pack != null) ...pack.songs.map((s) => s.path)];
  final sign = _signOf(dataFolder, packsFolder, custom, pack);
  final file = File('$dataFolder/$songOrderName');
  final kept = await _read(file, sign, all.length);
  if (kept != null) return kept;
  // Each name is made once: made at every comparison, 60,000 songs took a TV's whole screen for seconds (Android closed the app).
  final named = [for (final p in all) (songNameOf(p).toLowerCase(), p)];
  named.sort((a, b) => a.$1.compareTo(b.$1));
  final found = [for (final n in named) n.$2];
  if (Directory(dataFolder).existsSync()) await _write(file, sign, found);
  return found;
}

/// What the order was made from. The owner's files and the edited songs are summed up in one short code.
String _signOf(String dataFolder, String packsFolder, List<String> custom, SongPack? pack) {
  final edited = <String>[];
  if (pack != null) {
    for (final e in pack.edited.entries) {
      try {
        final s = File(e.value).statSync();
        edited.add('${e.key}=${e.value}:${s.size}:${s.modified.millisecondsSinceEpoch}');
      } on FileSystemException {
        edited.add('${e.key}=${e.value}');
      }
    }
    edited.sort();
  }
  final own = crypto.md5.convert(utf8.encode([...custom, '|', ...edited].join('\n'))).toString();
  return 'rules=$_rules|${packFilesSign(dataFolder, packsFolder)}|$own';
}

/// The kept order, or null when there is none, it was made from other songs, or it does not hold [count] songs.
Future<List<String>?> _read(File file, String sign, int count) async {
  try {
    if (!file.existsSync()) return null;
    final lines = const LineSplitter().convert(await file.readAsString());
    if (lines.length < 2 || lines[0] != _head || lines[1] != sign) return null;
    final paths = lines.sublist(2);
    return paths.length == count ? paths : null;
  } catch (_) {
    return null;
  }
}

Future<void> _write(File file, String sign, List<String> paths) async {
  try {
    await file.writeAsString('$_head\n$sign\n${paths.join('\n')}\n', flush: true);
  } catch (_) {
    // A folder that cannot be written to: the songs are sorted again next time.
  }
}
