/// Our own song pack: thousands of karaoke songs in two files instead of thousands of loose files.
///
/// `songs.rtidx` lists every song (number, title, artist) and where it sits in `songs.rtpack`; the pack holds each song
/// squeezed (raw deflate) and then scrambled with AES-256-CTR. The format and the key are our own.
///
/// Honest limit: the key is built from a secret inside the app, so this keeps the songs from being read or copied by
/// opening the files, it is not protection against someone who takes the app apart.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import '../../core/plain_error.dart';
import 'karaoke_names.dart' show capitalise;

const packIndexName = 'songs.rtidx';
const packDataName = 'songs.rtpack';

/// Where the owner puts small packs of their own (`name.rtidx` with `name.rtpack` beside it, folders inside too): all are read by themselves.
const myPacksFolder = '/storage/emulated/0/RemoteTunes/MyPacks';

/// A song in a pack is named in lists and paths as `pack:000145`.
const packPathPrefix = 'pack:';

bool isPackPath(String path) => path.startsWith(packPathPrefix);

String packPathOf(int number) => '$packPathPrefix${number.toString().padLeft(6, '0')}';

int? packNumberOf(String path) => isPackPath(path) ? int.tryParse(path.substring(packPathPrefix.length)) : null;

class PackSong {
  const PackSong({required this.number, required this.title, required this.artist, required this.offset, required this.packed, required this.size});

  final int number;
  final String title;
  final String artist;
  final int offset;
  final int packed;
  final int size;

  String get path => packPathOf(number);
  String get label => artist.isEmpty ? title : '$title - $artist';
}

class SongPackException implements Exception, PlainError {
  const SongPackException(this.message);
  @override
  final String message;
  @override
  String toString() => message;
}

const _secret = 'rt-pack/7Qk2-vE9m-Lx4d-Zp8s-Hn3w-Ty6c';

Future<SecretKey> _key(Uint8List salt) async => SecretKey(crypto.sha256.convert([...salt, ...utf8.encode(_secret)]).bytes);

List<int> _nonce(Uint8List salt, int number) => [...crypto.sha256.convert([...salt, ...utf8.encode('n$number')]).bytes.sublist(0, 8), 0, 0, 0, 0, 0, 0, 0, 0];

final _aes = AesCtr.with256bits(macAlgorithm: MacAlgorithm.empty);

Future<Uint8List> _scramble(Uint8List data, Uint8List salt, int number) async {
  final box = await _aes.encrypt(data, secretKey: await _key(salt), nonce: _nonce(salt, number));
  return Uint8List.fromList(box.cipherText);
}

Future<Uint8List> _unscramble(Uint8List data, Uint8List salt, int number) async {
  final plain = await _aes.decrypt(SecretBox(data, nonce: _nonce(salt, number), mac: Mac.empty), secretKey: await _key(salt));
  return Uint8List.fromList(plain);
}

/// "000145 - Hark the Herald Angels Sing - Christmas Song.mid" as (145, title, artist); null if there is no number.
({int number, String title, String artist})? parseSongFileName(String fileName) {
  var name = fileName;
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  final m = RegExp(r'^\s*(\d+)\s*-\s*(.+)$').firstMatch(name);
  if (m == null) return null;
  final rest = m.group(2)!.trim();
  final cut = rest.lastIndexOf(' - ');
  final title = cut > 0 ? rest.substring(0, cut).trim() : rest;
  final artist = cut > 0 ? rest.substring(cut + 3).trim() : '';
  return (number: int.parse(m.group(1)!), title: title, artist: artist);
}

/// Builds `songs.rtidx` and `songs.rtpack` in [outDir] from the numbered `.mid`/`.kar` files of [source].
/// Returns how many songs went in; [skipped] gets the names of files that have no number.
/// The files are `songs.rtidx` and `songs.rtpack`, or `<name>.rtidx` and `<name>.rtpack` for a small pack of your own.
Future<int> buildSongPack(Directory source, Directory outDir, {void Function(int done, int total)? onProgress, List<String>? skipped, Uint8List? salt, String name = 'songs'}) async {
  final files = <(File, ({int number, String title, String artist}))>[];
  await for (final e in source.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final name = e.uri.pathSegments.last;
    final ext = name.toLowerCase();
    if (!(ext.endsWith('.mid') || ext.endsWith('.kar') || ext.endsWith('.midi'))) continue;
    final info = parseSongFileName(name);
    if (info == null) {
      skipped?.add(name);
      continue;
    }
    files.add((e, info));
  }
  files.sort((a, b) => a.$2.number.compareTo(b.$2.number));
  final seen = <int>{};
  final songs = <PackSong>[];
  final saltBytes = salt ?? _randomSalt();
  await outDir.create(recursive: true);
  final pack = File('${outDir.path}${Platform.pathSeparator}$name.rtpack').openSync(mode: FileMode.write);
  try {
    pack.writeFromSync([...ascii.encode('RTPK'), 1, ...saltBytes]);
    var at = 4 + 1 + 16;
    var done = 0;
    for (final (file, info) in files) {
      done++;
      if (!seen.add(info.number)) {
        skipped?.add('${file.uri.pathSegments.last} (number used twice)');
        continue;
      }
      final raw = await file.readAsBytes();
      final packed = Uint8List.fromList(ZLibCodec(raw: true, level: 9).encode(raw));
      final sealed = await _scramble(packed, saltBytes, info.number);
      pack.writeFromSync(sealed);
      songs.add(PackSong(number: info.number, title: info.title, artist: info.artist, offset: at, packed: sealed.length, size: raw.length));
      at += sealed.length;
      onProgress?.call(done, files.length);
    }
  } finally {
    pack.closeSync();
  }
  final index = BytesBuilder();
  index.add([...ascii.encode('RTIX'), 1]);
  index.add(saltBytes);
  final head = ByteData(4)..setUint32(0, songs.length, Endian.little);
  index.add(head.buffer.asUint8List());
  for (final s in songs) {
    final title = utf8.encode(s.title);
    final artist = utf8.encode(s.artist);
    final b = ByteData(16)
      ..setUint32(0, s.number, Endian.little)
      ..setUint32(4, s.offset, Endian.little)
      ..setUint32(8, s.packed, Endian.little)
      ..setUint32(12, s.size, Endian.little);
    index.add(b.buffer.asUint8List());
    index.add([title.length & 255, title.length >> 8, ...title, artist.length & 255, artist.length >> 8, ...artist]);
  }
  await File('${outDir.path}${Platform.pathSeparator}$name.rtidx').writeAsBytes(index.takeBytes());
  return songs.length;
}

Uint8List _randomSalt() {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// The MIDI bytes of a karaoke song: from the pack for a `pack:` path, else from the file.
Future<Uint8List> readSongBytes(String path) async {
  final number = packNumberOf(path);
  if (number == null) return File(path).readAsBytes();
  final pack = SongPack.current;
  if (pack == null) throw const SongPackException('The song pack is not open.');
  // The owner's own copy of it (RemoteTunes/MyKarMid/Edited) plays instead; gone, the pack's plays again.
  if (pack.edited[number] case final own?) {
    final file = File(own);
    if (file.existsSync()) return file.readAsBytes();
  }
  return pack.bytes(number);
}

/// An opened pack: the list of songs in memory, a song's bytes read from the file when it is wanted.
class SongPack {
  SongPack._(this._dataPath, this._salt, this.songs, [this._owners]) : _byNumber = {for (final s in songs) s.number: s};

  /// A pack with only its list of songs (a test looks songs up in it; none can be read).
  SongPack.forTest(List<PackSong> songs) : this._('', Uint8List(0), songs);

  /// Several packs as one (the main one first, then the small ones of the owner). A number that an earlier pack has already is not
  /// taken again: the song is left out, and how many were left out of each pack is told in [clashes] (by the pack's name).
  static SongPack merge(List<(String, SongPack)> parts, {Map<String, int>? clashes}) {
    final songs = <PackSong>[];
    final owners = <int, SongPack>{};
    for (final (name, pack) in parts) {
      for (final s in pack.songs) {
        if (owners.containsKey(s.number)) {
          if (clashes != null) clashes[name] = (clashes[name] ?? 0) + 1;
          continue;
        }
        owners[s.number] = pack;
        songs.add(s);
      }
    }
    return SongPack._('', Uint8List(0), songs, owners);
  }

  final Map<int, SongPack>? _owners;

  /// The pack in use (the library screen sets it) so a name can be shown for a `pack:` path anywhere.
  static SongPack? current;

  final String _dataPath;
  final Uint8List _salt;
  final List<PackSong> songs;
  final Map<int, PackSong> _byNumber;

  PackSong? byNumber(int number) => _byNumber[number];

  /// Songs of the pack the owner changed: a plain file each (RemoteTunes/MyKarMid/Edited), played instead of the pack's. See
  /// edited_songs.dart.
  final Map<int, String> edited = {};

  /// The pack's own names of the songs in [edited].
  final Map<int, PackSong> _original = {};

  /// Song [number] plays from [file], named [title] and [artist] when the file has them (else the pack's names stay).
  void useEdited(int number, String file, {String? title, String? artist}) {
    final s = _original[number] ?? _asNamed[number] ?? _byNumber[number];
    if (s == null) return;
    _original[number] = s;
    edited[number] = file;
    final named = title != null && title.trim().isNotEmpty;
    _rename(PackSong(number: number, title: named ? title.trim() : s.title, artist: named ? (artist ?? '').trim() : s.artist, offset: s.offset, packed: s.packed, size: s.size));
  }

  /// Song [number] is the pack's again, with its names.
  void useOriginal(int number) {
    edited.remove(number);
    final s = _original.remove(number);
    if (s != null) _rename(s);
  }

  /// Goes up each time a song's names change (so a list made from [songs] is made again).
  int changes = 0;

  /// [s] has the names as written (in the pack, or in the owner's file): shown as they are, or with capitals (see [showCapitals]).
  void _rename(PackSong s) {
    changes++;
    if (_capitals) _asNamed[s.number] = s;
    final shown = _shown(s);
    _byNumber[s.number] = shown;
    final i = songs.indexWhere((x) => x.number == s.number);
    if (i >= 0) songs[i] = shown;
  }

  /// Names shown with a capital letter on each word ("How Do I Live Without You"): only how they are shown, the pack is not changed.
  bool get capitals => _capitals;
  bool _capitals = false;

  /// The names as written, of the songs shown with capitals.
  final Map<int, PackSong> _asNamed = {};

  PackSong _shown(PackSong s) => _capitals ? _capitalised(s) : s;

  static PackSong _capitalised(PackSong s, [(String, String)? made]) =>
      PackSong(number: s.number, title: made?.$1 ?? capitalise(s.title), artist: made?.$2 ?? capitalise(s.artist), offset: s.offset, packed: s.packed, size: s.size);

  /// Shows the names with capitals, or as written. [made]: names with capitals made before (kept in a file, see pack_capitals.dart),
  /// by number; only the songs not in it are worked out. A few thousand at a time, with a pause between (60,000 names keep a TV's
  /// screen and remote waiting otherwise); one change after the other when asked again meanwhile.
  Future<void> showCapitals(bool on, {Map<int, (String, String)>? made}) => _capitalising = _capitalising.then((_) => _showCapitals(on, made));
  Future<void> _capitalising = Future<void>.value();

  Future<void> _showCapitals(bool on, Map<int, (String, String)>? made) async {
    if (on == _capitals) return;
    _capitals = on;
    for (var i = 0; i < songs.length; i++) {
      if (i > 0 && i % 2000 == 0) await Future<void>.delayed(Duration.zero);
      final named = _asNamed[songs[i].number] ?? songs[i];
      if (on) _asNamed[named.number] = named;
      final shown = on ? _capitalised(named, _original.containsKey(named.number) ? null : made?[named.number]) : named;
      songs[i] = shown;
      _byNumber[shown.number] = shown;
    }
    if (!on) _asNamed.clear();
    changes++;
  }

  /// The pack's own names with capitals, to be kept (a changed song gives the pack's names, not those of its file). Only while
  /// [capitals] is on.
  Iterable<PackSong> get capitalsToKeep sync* {
    for (final s in songs) {
      final own = _original[s.number];
      yield own == null ? s : _capitalised(own);
    }
  }

  PackSong? byPath(String path) {
    final n = packNumberOf(path);
    return n == null ? null : _byNumber[n];
  }

  /// Opens the pack whose index is [indexPath]; the data file sits beside it.
  static Future<SongPack> open(String indexPath) async {
    final idx = await File(indexPath).readAsBytes();
    if (idx.length < 26 || ascii.decode(idx.sublist(0, 4), allowInvalid: true) != 'RTIX' || idx[4] != 1) {
      throw const SongPackException('That is not a song pack index.');
    }
    final salt = Uint8List.fromList(idx.sublist(5, 21));
    final data = File(indexPath.toLowerCase().endsWith('.rtidx') ? '${indexPath.substring(0, indexPath.length - 6)}.rtpack' : indexPath);
    if (!data.existsSync()) throw const SongPackException('The song pack file is missing next to its index.');
    final raf = data.openSync();
    try {
      final head = raf.readSync(21);
      if (head.length < 21 || ascii.decode(head.sublist(0, 4), allowInvalid: true) != 'RTPK' || !_same(head.sublist(5, 21), salt)) {
        throw const SongPackException('The song pack and its index do not belong together.');
      }
    } finally {
      raf.closeSync();
    }
    final view = ByteData.sublistView(idx);
    final count = view.getUint32(21, Endian.little);
    var at = 25;
    final songs = <PackSong>[];
    for (var i = 0; i < count; i++) {
      if (at + 18 > idx.length) throw const SongPackException('The song pack index is cut short.');
      final number = view.getUint32(at, Endian.little);
      final offset = view.getUint32(at + 4, Endian.little);
      final packed = view.getUint32(at + 8, Endian.little);
      final size = view.getUint32(at + 12, Endian.little);
      at += 16;
      final tl = idx[at] | idx[at + 1] << 8;
      at += 2;
      final title = utf8.decode(idx.sublist(at, at + tl), allowMalformed: true);
      at += tl;
      final al = idx[at] | idx[at + 1] << 8;
      at += 2;
      final artist = utf8.decode(idx.sublist(at, at + al), allowMalformed: true);
      at += al;
      songs.add(PackSong(number: number, title: title, artist: artist, offset: offset, packed: packed, size: size));
    }
    return SongPack._(data.path, salt, songs);
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The MIDI file of one song.
  Future<Uint8List> bytes(int number) async {
    final owner = _owners?[number];
    if (owner != null) return owner.bytes(number);
    final s = _byNumber[number];
    if (s == null) throw const SongPackException('That song is not in the pack.');
    final raf = await File(_dataPath).open();
    final Uint8List sealed;
    try {
      await raf.setPosition(s.offset);
      sealed = await raf.read(s.packed);
    } finally {
      await raf.close();
    }
    if (sealed.length != s.packed) throw const SongPackException('The song pack is cut short.');
    try {
      final packed = await _unscramble(sealed, _salt, number);
      return Uint8List.fromList(ZLibCodec(raw: true).decode(packed));
    } on FormatException {
      throw const SongPackException('That song could not be opened from the pack.');
    }
  }
}

/// The packs of [folder]: every `name.rtidx` that has its `name.rtpack` beside it (folders inside too), in the order of their paths.
/// [problems] gets a line for each that could not be read.
Future<List<(String, SongPack)>> openPacksIn(Directory folder, {List<String>? problems}) async {
  final found = <(String, SongPack)>[];
  if (!folder.existsSync()) return found;
  final indexes = <File>[];
  try {
    for (final e in folder.listSync(recursive: true, followLinks: false)) {
      if (e is File && e.path.toLowerCase().endsWith('.rtidx')) indexes.add(e);
    }
  } on FileSystemException {
    return found;
  }
  indexes.sort((a, b) => a.path.compareTo(b.path));
  for (final f in indexes) {
    final name = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.rtidx$', caseSensitive: false), '');
    try {
      found.add((name, await SongPack.open(f.path)));
    } on SongPackException catch (e) {
      problems?.add('$name: ${e.message}');
    } catch (_) {
      problems?.add('$name: could not be read.');
    }
  }
  return found;
}

/// What a result kept beside the packs was made from: each pack index of [dataFolder] and [packsFolder], its size and when it was
/// written (a pack changed or added makes it otherwise).
String packFilesSign(String dataFolder, String packsFolder) {
  final files = <File>[File('$dataFolder/$packIndexName')];
  try {
    final dir = Directory(packsFolder);
    if (dir.existsSync()) {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File && e.path.toLowerCase().endsWith('.rtidx')) files.add(e);
      }
    }
  } on FileSystemException {
    // A folder that cannot be listed counts as no small packs.
  }
  final parts = <String>[];
  for (final f in files) {
    try {
      if (!f.existsSync()) continue;
      final s = f.statSync();
      parts.add('${f.uri.pathSegments.last}:${s.size}:${s.modified.millisecondsSinceEpoch}');
    } on FileSystemException {
      parts.add('${f.uri.pathSegments.last}:?');
    }
  }
  parts.sort();
  return parts.join('|');
}
