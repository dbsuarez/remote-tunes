/// Karaoke files in a zip (songs, background videos, soundfonts...), as one gets from the owner of another phone: each
/// file goes to its own folder in RemoteTunes. A file that is already there is never replaced.
///
/// The zip is read bit by bit (it can be gigabytes), so it needs no room in memory.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

const karaokeRoot = '/storage/emulated/0/RemoteTunes';

/// The folders of RemoteTunes that a karaoke zip can fill, and what is in them.
const karaokeFolders = {
  'DATA': 'The song pack',
  'MyPacks': 'Extra song packs',
  'MyKarMid': 'Karaoke files (.kar, .mid)',
  'SF': 'Soundfonts',
  'BGV': 'Background videos',
  'BGP': 'Background pictures',
  'Fonts': 'Fonts for the words',
  'Sounds': 'Party sounds',
  'Vocal Numbers': 'Spoken numbers',
  'Texts': 'Party texts (party_texts.txt)',
  'MP3s': 'MP3s for the party',
};

/// (A zip made before the sounds were put together: its Score and Applause go to Sounds.)
final _folderNamed = {for (final f in karaokeFolders.keys) f.toLowerCase(): f, 'score': 'Sounds', 'applause': 'Sounds'};

class KaraokeZipException implements Exception {
  const KaraokeZipException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The owner stopped it.
class KaraokeZipStopped implements Exception {
  const KaraokeZipStopped();
}

/// A file inside a zip.
class ZipItem {
  const ZipItem({required this.name, required this.method, required this.flags, required this.crc, required this.packed, required this.size, required this.offset});

  final String name;
  final int method;
  final int flags;
  final int crc;
  final int packed;
  final int size;

  /// Where its local header is.
  final int offset;
}

/// Where the file [name] of a zip goes, from the RemoteTunes folder on ("BGV/View/a.mp4"); null: it is not a karaoke file.
String? karaokePlaceOf(String name) {
  final parts = name.replaceAll(r'\', '/').split('/').where((s) => s.isNotEmpty && s != '.').toList();
  if (parts.isEmpty) return null;
  // Never out of the folder, and no name a phone cannot keep.
  if (parts.any((s) => s == '..' || s.contains(RegExp(r'[<>:"|?*\x00-\x1f]')))) return null;
  final last = parts.last.toLowerCase();
  if (parts.any((s) => s.startsWith('.') || s == '__MACOSX') || last == 'thumbs.db' || last == 'desktop.ini') return null;
  for (var i = 0; i < parts.length - 1; i++) {
    final folder = _folderNamed[parts[i].toLowerCase()];
    if (folder != null) return [folder, ...parts.skip(i + 1)].join('/');
  }
  // A loose file whose kind says where it belongs.
  if (last.endsWith('.rtidx') || last.endsWith('.rtpack')) return '${last.startsWith('songs.') ? 'DATA' : 'MyPacks'}/${parts.last}';
  if (last.endsWith('.sf2') || last.endsWith('.sf3')) return 'SF/${parts.last}';
  return null;
}

/// What a zip would add.
class KaraokeZipPlan {
  const KaraokeZipPlan({required this.zip, required this.add, required this.kept, required this.unknown});

  final File zip;

  /// The files to write, with their place in RemoteTunes.
  final List<(ZipItem, String)> add;

  /// Files that are already there (they stay as they are).
  final int kept;

  /// Files that are not karaoke files.
  final int unknown;

  int get bytes => add.fold(0, (n, a) => n + a.$1.size);

  /// How many files go in each folder.
  Map<String, int> get folders {
    final out = <String, int>{};
    for (final f in karaokeFolders.keys) {
      final n = add.where((a) => a.$2.startsWith('$f/')).length;
      if (n > 0) out[f] = n;
    }
    return out;
  }
}

/// The list of files in [zip].
Future<List<ZipItem>> readZipList(File zip) async {
  const broken = KaraokeZipException('That is not a zip file, or it did not arrive whole. Get it again.');
  const tooLarge = KaraokeZipException('That zip is too large (over 4 GB). Make smaller ones.');
  final f = await zip.open();
  try {
    final length = await f.length();
    if (length < 22) throw broken;
    // The end of the list is at the end of the file (a comment can follow it).
    final tailSize = min(length, 22 + 0xffff);
    await f.setPosition(length - tailSize);
    final tail = await f.read(tailSize);
    final t = ByteData.sublistView(tail);
    var end = -1;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (t.getUint32(i, Endian.little) == 0x06054b50) {
        end = i;
        break;
      }
    }
    if (end < 0) throw broken;
    final count = t.getUint16(end + 10, Endian.little);
    final listSize = t.getUint32(end + 12, Endian.little);
    final listAt = t.getUint32(end + 16, Endian.little);
    if (count == 0xffff || listSize == 0xffffffff || listAt == 0xffffffff) throw tooLarge;
    if (listAt + listSize > length) throw broken;
    await f.setPosition(listAt);
    final list = await f.read(listSize);
    final d = ByteData.sublistView(list);
    final out = <ZipItem>[];
    var at = 0;
    for (var i = 0; i < count; i++) {
      if (at + 46 > list.length || d.getUint32(at, Endian.little) != 0x02014b50) throw broken;
      final nameSize = d.getUint16(at + 28, Endian.little), extra = d.getUint16(at + 30, Endian.little), comment = d.getUint16(at + 32, Endian.little);
      if (at + 46 + nameSize > list.length) throw broken;
      final item = ZipItem(
        name: _text(Uint8List.sublistView(list, at + 46, at + 46 + nameSize)),
        flags: d.getUint16(at + 8, Endian.little),
        method: d.getUint16(at + 10, Endian.little),
        crc: d.getUint32(at + 16, Endian.little),
        packed: d.getUint32(at + 20, Endian.little),
        size: d.getUint32(at + 24, Endian.little),
        offset: d.getUint32(at + 42, Endian.little),
      );
      if (item.size == 0xffffffff || item.packed == 0xffffffff || item.offset == 0xffffffff) throw tooLarge;
      if (!item.name.endsWith('/') && !item.name.endsWith(r'\')) out.add(item);
      at += 46 + nameSize + extra + comment;
    }
    return out;
  } finally {
    await f.close();
  }
}

String _text(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes(bytes);
  }
}

/// Looks at [zip] and says what it would add to [root].
Future<KaraokeZipPlan> planKaraokeZip(File zip, {String root = karaokeRoot}) async {
  final add = <(ZipItem, String)>[];
  final seen = <String>{};
  var kept = 0, unknown = 0;
  String stem(String place) => place.substring(0, place.lastIndexOf('.')).toLowerCase();
  bool isPack(String place) => place.toLowerCase().endsWith('.rtidx') || place.toLowerCase().endsWith('.rtpack');
  // The two files of a song pack belong together: when one of them is here and is another one, neither is touched.
  final otherPacks = <String>{};
  for (final item in await readZipList(zip)) {
    final place = karaokePlaceOf(item.name);
    if (place == null) {
      unknown++;
      continue;
    }
    if (!seen.add(place.toLowerCase())) continue;
    final here = File('$root/$place');
    if (here.existsSync()) {
      kept++;
      if (isPack(place) && here.lengthSync() != item.size) otherPacks.add(stem(place));
    } else {
      add.add((item, place));
    }
  }
  final before = add.length;
  add.removeWhere((a) => isPack(a.$2) && otherPacks.contains(stem(a.$2)));
  kept += before - add.length;
  // The list of a pack comes last: a pack that was only half copied is not taken for a whole one.
  int rank(String place) => place.toLowerCase().endsWith('.rtidx') ? 1 : 0;
  add.sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2) - rank(b.$2) : a.$2.compareTo(b.$2));
  return KaraokeZipPlan(zip: zip, add: add, kept: kept, unknown: unknown);
}

/// Writes the files of [plan] in [root]. [progress] is told the bytes written so far; [stopped] is asked as it goes, and
/// a [KaraokeZipStopped] follows when it says so (the files that were already whole stay).
Future<int> addKaraokeZip(KaraokeZipPlan plan, {String root = karaokeRoot, void Function(int done)? progress, bool Function()? stopped}) async {
  var done = 0, files = 0;
  final zip = await plan.zip.open();
  try {
    for (final (item, place) in plan.add) {
      final to = File('$root/$place');
      if (to.existsSync()) continue;
      await to.parent.create(recursive: true);
      final part = File('${to.path}.part');
      try {
        await _extract(zip, item, part, (n) {
          done += n;
          progress?.call(done);
        }, stopped);
        await part.rename(to.path);
        files++;
      } catch (_) {
        try {
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
        rethrow;
      }
    }
  } finally {
    await zip.close();
  }
  return files;
}

Future<void> _extract(RandomAccessFile zip, ZipItem item, File to, void Function(int n) wrote, bool Function()? stopped) async {
  final bad = KaraokeZipException('"${item.name.split('/').last}" in that zip is damaged. Get the zip again.');
  if (item.flags & 1 != 0) throw const KaraokeZipException('That zip has a password. Make one without.');
  if (item.method != 0 && item.method != 8) throw const KaraokeZipException('That zip was made in a way the app cannot read. Make an ordinary one.');
  await zip.setPosition(item.offset);
  final head = await zip.read(30);
  if (head.length < 30) throw bad;
  final h = ByteData.sublistView(head);
  if (h.getUint32(0, Endian.little) != 0x04034b50) throw bad;
  await zip.setPosition(item.offset + 30 + h.getUint16(26, Endian.little) + h.getUint16(28, Endian.little));
  final inflate = item.method == 8 ? RawZLibFilter.inflateFilter(raw: true) : null;
  final out = await to.open(mode: FileMode.write);
  var left = item.packed, size = 0, crc = 0;
  Future<void> write(List<int> bytes) async {
    size += bytes.length;
    if (size > item.size) throw bad;
    crc = getCrc32(bytes, crc);
    await out.writeFrom(bytes);
    wrote(bytes.length);
  }

  Future<void> drain(bool end) async {
    for (List<int>? bytes; (bytes = inflate!.processed(flush: end, end: end)) != null;) {
      await write(bytes!);
    }
  }

  try {
    while (left > 0) {
      if (stopped?.call() ?? false) throw const KaraokeZipStopped();
      final bytes = await zip.read(min(left, 256 * 1024));
      if (bytes.isEmpty) throw bad;
      left -= bytes.length;
      if (inflate == null) {
        await write(bytes);
      } else {
        inflate.process(bytes, 0, bytes.length);
        await drain(false);
      }
    }
    if (inflate != null) await drain(true);
  } on FormatException {
    throw bad;
  } finally {
    await out.close();
  }
  if (size != item.size || crc != item.crc) throw bad;
}
