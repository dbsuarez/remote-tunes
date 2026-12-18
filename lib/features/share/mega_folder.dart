/// A MEGA public folder (the link the owner sends): its files, with their places under the folder, sizes, MEGA times and keys.
/// MEGA's own interface for public folders: `f` lists the folder, each node's key is decrypted with the link's key.
///
/// The link is a key to the owner's files: it is never logged (write *a MEGA link*).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'mega_crypto.dart';

const megaApi = 'https://g.api.mega.co.nz';

/// A MEGA folder link: the folder's id and its 16-byte key.
class MegaLink {
  MegaLink(this.id, this.key);

  final String id;
  final Uint8List key;

  static final _forms = [
    RegExp(r'mega(?:\.co)?\.nz/folder/([A-Za-z0-9_-]{8})#([A-Za-z0-9_,-]{22})(?![A-Za-z0-9_,-])'),
    RegExp(r'mega(?:\.co)?\.nz/#F!([A-Za-z0-9_-]{8})!([A-Za-z0-9_,-]{22})(?![A-Za-z0-9_,-])'),
  ];

  /// The first MEGA folder link in [text] (a chat message can be pasted whole), or null.
  static MegaLink? find(String text) {
    for (final form in _forms) {
      final m = form.firstMatch(text);
      if (m == null) continue;
      try {
        final key = megaB64(m.group(2)!);
        if (key.length == 16) return MegaLink(m.group(1)!, key);
      } catch (_) {}
    }
    return null;
  }

  String get text => 'https://mega.nz/folder/$id#${megaB64Encode(key)}';

  @override
  String toString() => 'a MEGA link';
}

/// A file of the folder: [rel] its place under the folder (`DATA/songs.rtpack`), [ts] when it was put in MEGA (seconds),
/// [key] its 16-byte AES key and [iv] the first 8 bytes of its counter.
typedef MegaFile = ({String rel, int size, int ts, String handle, Uint8List key, Uint8List iv});

typedef MegaFolder = ({String name, List<MegaFile> files});

sealed class MegaResult<T> {
  const MegaResult();
}

class MegaOk<T> extends MegaResult<T> {
  const MegaOk(this.value);
  final T value;
}

/// The link is wrong, or the owner removed the folder or its link.
class MegaGone<T> extends MegaResult<T> {
  const MegaGone();
}

/// MEGA's free download limit is reached for now.
class MegaLimit<T> extends MegaResult<T> {
  const MegaLimit();
}

/// MEGA did not answer (no internet, or MEGA is busy).
class MegaOffline<T> extends MegaResult<T> {
  const MegaOffline();
}

/// What MEGA's error number means (-3: busy, try again; -17, -18: over the limit; the rest: not there).
MegaResult<T> megaError<T>(int code) => switch (code) {
      -3 || -4 => MegaOffline<T>(),
      -17 || -18 => MegaLimit<T>(),
      _ => MegaGone<T>(),
    };

final _seq = math.Random();

/// One request to MEGA's interface for the folder [link]: the answer to [command], or the error it gave.
Future<MegaResult<Object?>> megaCall(MegaLink link, Map<String, Object?> command, {String api = megaApi, Duration timeout = const Duration(seconds: 30)}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.postUrl(Uri.parse('$api/cs?id=${_seq.nextInt(1 << 30)}&n=${link.id}'));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode([command]));
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout * 4);
    if (response.statusCode == 509) return const MegaLimit();
    if (response.statusCode != 200) return const MegaOffline();
    final answer = jsonDecode(body);
    if (answer is int) return megaError(answer);
    if (answer is! List || answer.isEmpty) return const MegaGone();
    if (answer.first is int) return megaError(answer.first as int);
    return MegaOk(answer.first);
  } on FormatException {
    return const MegaGone();
  } catch (_) {
    return const MegaOffline();
  } finally {
    client.close(force: true);
  }
}

/// The files of the folder [link].
Future<MegaResult<MegaFolder>> fetchMegaFolder(MegaLink link, {String api = megaApi}) async {
  final r = await megaCall(link, {'a': 'f', 'c': 1, 'ca': 1, 'r': 1}, api: api);
  switch (r) {
    case MegaOk(:final value):
      final nodes = value is Map ? value['f'] : null;
      final folder = nodes is List ? readMegaNodes(nodes, link.key) : null;
      return folder == null ? const MegaGone() : MegaOk(folder);
    case MegaLimit():
      return const MegaLimit();
    case MegaOffline():
      return const MegaOffline();
    case MegaGone():
      return const MegaGone();
  }
}

/// The folder in MEGA's list [nodes], read with [folderKey]; null when it cannot be read (a wrong key).
MegaFolder? readMegaNodes(List nodes, Uint8List folderKey) {
  final maps = [for (final n in nodes) if (n is Map && n['h'] is String && n['t'] is int) n];
  if (maps.isEmpty) return null;
  final handles = {for (final n in maps) n['h'] as String};
  // The shared folder itself: the node whose parent is not in the list (MEGA lists it first).
  final root = maps.firstWhere((n) => !handles.contains(n['p']), orElse: () => maps.first);
  final rootHandle = root['h'] as String;

  final names = <String, String>{};
  final parents = <String, String?>{};
  final files = <String, ({int size, int ts, Uint8List key, Uint8List iv})>{};
  for (final n in maps) {
    final h = n['h'] as String;
    final t = n['t'] as int;
    if (t != 0 && t != 1) continue;
    try {
      final nodeKey = megaEcbDecrypt(folderKey, megaB64(_keyFor(n['k'] as String, rootHandle)));
      Uint8List key;
      if (t == 0) {
        if (nodeKey.length != 32) continue;
        key = Uint8List(16);
        for (var i = 0; i < 16; i++) {
          key[i] = nodeKey[i] ^ nodeKey[16 + i];
        }
        files[h] = (size: (n['s'] as num?)?.toInt() ?? 0, ts: (n['ts'] as num?)?.toInt() ?? 0, key: key, iv: Uint8List.fromList(nodeKey.sublist(16, 24)));
      } else {
        if (nodeKey.length != 16) continue;
        key = nodeKey;
      }
      final name = _name(key, n['a'] as String);
      if (name == null) continue;
      names[h] = name;
      parents[h] = n['p'] as String?;
    } catch (_) {}
  }
  if (!names.containsKey(rootHandle)) return null;

  String? pathOf(String h) {
    final parts = <String>[];
    var at = h;
    for (var guard = 0; at != rootHandle; guard++) {
      final name = names[at];
      if (name == null || guard > 64 || name.isEmpty || name == '.' || name == '..' || name.contains('/') || name.contains('\\')) return null;
      parts.add(name);
      final p = parents[at];
      if (p == null) return null;
      at = p;
    }
    if (parts.isEmpty) return null;
    final rel = parts.reversed.toList();
    if (rel.length > 1 && (rel.first == 'Score' || rel.first == 'Applause')) rel[0] = 'Sounds';
    return rel.join('/');
  }

  final out = <MegaFile>[];
  for (final e in files.entries) {
    final rel = pathOf(e.key);
    if (rel == null) continue;
    final f = e.value;
    out.add((rel: rel, size: f.size, ts: f.ts, handle: e.key, key: f.key, iv: f.iv));
  }
  return (name: names[rootHandle]!, files: out);
}

/// A node's key for this folder: of its `handle:key` pairs, the shared folder's, else the first.
String _keyFor(String k, String rootHandle) {
  final pairs = k.split('/');
  for (final p in pairs) {
    final i = p.indexOf(':');
    if (i > 0 && p.substring(0, i) == rootHandle) return p.substring(i + 1);
  }
  final first = pairs.first;
  return first.substring(first.indexOf(':') + 1);
}

/// A node's name from its attributes (`MEGA{"n":…}`), or null (not readable with this key).
String? _name(Uint8List key, String a) {
  final plain = megaCbcDecrypt(key, megaB64(a));
  var end = plain.length;
  while (end > 0 && plain[end - 1] == 0) {
    end--;
  }
  if (end < 4 || plain[0] != 0x4d || plain[1] != 0x45 || plain[2] != 0x47 || plain[3] != 0x41) return null;
  final m = jsonDecode(utf8.decode(plain.sublist(4, end)));
  return m is Map && m['n'] is String ? m['n'] as String : null;
}
