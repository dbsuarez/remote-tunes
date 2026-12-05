/// The phone's small web server for casting music: the TV fetches the song (and its cover) from here. Only library songs, only with
/// the key made for this cast, and a song plays and can be moved in (it understands ranges, as a player asks for them).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../player/server/player_library.dart';

class CastFileServer {
  CastFileServer(this.library);

  final PlayerLibrary library;
  HttpServer? _http;

  /// What the TV must give with each request.
  final key = base64Url.encode(List<int>.generate(12, (_) => math.Random.secure().nextInt(256))).replaceAll('=', '');

  int get port => _http?.port ?? 0;

  Future<int> start() async {
    _http ??= await shelf_io.serve(_handle, InternetAddress.anyIPv4, 0);
    return _http!.port;
  }

  Future<void> stop() async {
    await _http?.close(force: true);
    _http = null;
  }

  Future<Response> _handle(Request request) async {
    final segs = request.url.pathSegments;
    if (segs.length != 3 || segs[0] != 'cast' || request.url.queryParameters['k'] != key) return Response.forbidden('Not allowed.');
    final id = int.tryParse(segs[2]);
    if (id == null) return Response.notFound('No such song.');
    if (segs[1] == 'art') {
      final bytes = await library.artThumbnail(id, size: 600);
      if (bytes == null) return Response.notFound('No cover.');
      return Response.ok(bytes, headers: {'content-type': _isPng(bytes) ? 'image/png' : 'image/jpeg', 'content-length': '${bytes.length}'});
    }
    if (segs[1] != 'audio') return Response.notFound('No such thing.');
    final file = await library.audioFileFor(id);
    if (file == null) return Response.notFound('No such song.');
    try {
      final size = await file.length();
      final type = _typeOf(file.path);
      var start = 0;
      var end = size - 1;
      var status = 200;
      final range = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(request.headers['range'] ?? '');
      if (range != null && size > 0) {
        final from = range.group(1)!;
        final to = range.group(2)!;
        if (from.isEmpty && to.isNotEmpty) {
          start = math.max(0, size - int.parse(to));
        } else if (from.isNotEmpty) {
          start = int.parse(from);
          if (to.isNotEmpty) end = math.min(end, int.parse(to));
        }
        if (start > end || start >= size) {
          return Response(416, headers: {'content-range': 'bytes */$size'});
        }
        status = 206;
      }
      return Response(
        status,
        body: file.openRead(start, end + 1),
        headers: {
          'content-type': type,
          'accept-ranges': 'bytes',
          'content-length': '${end - start + 1}',
          if (status == 206) 'content-range': 'bytes $start-$end/$size',
        },
      );
    } on FileSystemException {
      return Response.notFound('No such song.');
    }
  }

  static bool _isPng(Uint8List b) => b.length > 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

  static String _typeOf(String path) {
    final dot = path.lastIndexOf('.');
    return switch (dot < 0 ? '' : path.substring(dot + 1).toLowerCase()) {
      'mp3' => 'audio/mpeg',
      'm4a' || 'aac' => 'audio/mp4',
      'ogg' || 'opus' => 'audio/ogg',
      'flac' => 'audio/flac',
      'wav' => 'audio/wav',
      _ => 'application/octet-stream',
    };
  }
}
