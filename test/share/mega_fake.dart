// A fake MEGA public folder for tests: files encrypted the way MEGA does, served by a real local server (its `cs` interface and
// its download addresses). Its key is made up here; no real link is ever used in a test.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:remote_tunes/features/share/mega_crypto.dart';
import 'package:remote_tunes/features/share/mega_folder.dart';

class MegaFake {
  MegaFake._(this.folderKey, this.nodes, this._data, this.handleOf);

  static const folderId = 'FaKe1234';
  final Uint8List folderKey;
  final List<Map<String, Object?>> nodes;
  final Map<String, ({Uint8List key, Uint8List iv, List<int> bytes})> _data;

  /// Each file's handle, by its path under the top folder.
  final Map<String, String> handleOf;

  /// The folder was removed (the list answers -9).
  bool gone = false;

  /// After this many bytes were sent, downloads answer 509 (MEGA's limit).
  int? limitAfter;

  int _sent = 0;
  int downloads = 0;
  final ranges = <String?>[];
  HttpServer? _server;

  String get api => 'http://127.0.0.1:${_server!.port}';
  MegaLink get link => MegaLink(folderId, folderKey);

  static final _random = math.Random(7);
  static Uint8List _bytes(int n) => Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

  /// [files] by path under the top folder [root]. [addedLater]: each node's key comes after another one (as for files added
  /// after the folder was shared).
  static MegaFake build(Map<String, List<int>> files, {String root = 'RemoteTunes', bool addedLater = false, int ts = 1700000000}) {
    final folderKey = _bytes(16);
    final nodes = <Map<String, Object?>>[];
    final data = <String, ({Uint8List key, Uint8List iv, List<int> bytes})>{};
    final handleOf = <String, String>{};
    final folders = <String, String>{};
    var count = 0;
    String handle() => 'h${(count++).toString().padLeft(7, '0')}';
    String rootHandle = '';

    String attr(Uint8List key, String name) {
      final plain = utf8.encode('MEGA${jsonEncode({'n': name})}');
      final padded = Uint8List(((plain.length + 15) ~/ 16) * 16)..setRange(0, plain.length, plain);
      return megaB64Encode(megaCbcEncrypt(key, padded));
    }

    String k(Uint8List nodeKey) {
      final mine = '$rootHandle:${megaB64Encode(megaEcbEncrypt(folderKey, nodeKey))}';
      return addedLater ? 'zzzzzzzz:${megaB64Encode(_bytes(nodeKey.length))}/$mine' : mine;
    }

    String folder(String path, String? parent) {
      final h = handle();
      if (parent == null) rootHandle = h;
      final key = _bytes(16);
      nodes.add({'h': h, 'p': parent ?? 'outside1', 't': 1, 'a': attr(key, path.split('/').last), 'k': k(key), 'ts': ts});
      return h;
    }

    final top = folder(root, null);
    String folderOf(String dir) {
      if (dir.isEmpty) return top;
      return folders[dir] ??= folder(dir, folderOf(dir.contains('/') ? dir.substring(0, dir.lastIndexOf('/')) : ''));
    }

    for (final e in files.entries) {
      final dir = e.key.contains('/') ? e.key.substring(0, e.key.lastIndexOf('/')) : '';
      final parent = folderOf(dir);
      final aesKey = _bytes(16), iv = _bytes(8), mac = _bytes(8);
      final high = Uint8List(16)..setRange(0, 8, iv)..setRange(8, 16, mac);
      final full = Uint8List(32);
      for (var i = 0; i < 16; i++) {
        full[i] = aesKey[i] ^ high[i];
        full[16 + i] = high[i];
      }
      final h = handle();
      handleOf[e.key] = h;
      data[h] = (key: aesKey, iv: iv, bytes: e.value);
      nodes.add({'h': h, 'p': parent, 't': 0, 'a': attr(aesKey, e.key.split('/').last), 'k': k(full), 's': e.value.length, 'ts': ts});
    }
    return MegaFake._(folderKey, nodes, data, handleOf);
  }

  /// Replaces a file's bytes and time (the owner uploaded a new one).
  void replace(String path, List<int> bytes, int ts) {
    final h = handleOf[path]!;
    final d = _data[h]!;
    _data[h] = (key: d.key, iv: d.iv, bytes: bytes);
    final n = nodes.firstWhere((n) => n['h'] == h);
    n['s'] = bytes.length;
    n['ts'] = ts;
  }

  Future<void> serve() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle);
  }

  Future<void> close() async => _server?.close(force: true);

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    try {
      if (r.uri.path == '/cs' && r.method == 'POST') {
        final body = jsonDecode(await utf8.decodeStream(r)) as List;
        final cmd = body.first as Map;
        Object answer;
        if (r.uri.queryParameters['n'] != folderId || gone) {
          answer = -9;
        } else if (cmd['a'] == 'f') {
          answer = [{'f': nodes}];
        } else if (cmd['a'] == 'g') {
          final d = _data[cmd['n']];
          answer = d == null ? [-9] : [{'g': '$api/dl/${cmd['n']}', 's': d.bytes.length}];
        } else {
          answer = [-2];
        }
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(answer));
      } else if (r.uri.path.startsWith('/dl/')) {
        downloads++;
        final range = r.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        final d = _data[r.uri.pathSegments.last];
        if (d == null) {
          res.statusCode = 404;
        } else if (limitAfter != null && _sent >= limitAfter!) {
          res.statusCode = 509;
        } else {
          final from = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
          final out = MegaCtr(d.key, d.iv, from).process(d.bytes.sublist(from));
          res.statusCode = range == null ? 200 : 206;
          res.contentLength = out.length;
          _sent += out.length;
          res.add(out);
        }
      } else {
        res.statusCode = 404;
      }
    } finally {
      await res.close();
    }
  }
}
