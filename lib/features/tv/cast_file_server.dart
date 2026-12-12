/// The phone's small web server for casting music: the TV fetches the song (and its cover) from here. Only library songs, only with
/// the key made for this cast, and a song plays and can be moved in (it understands ranges, as a player asks for them).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../core/serve_file.dart';
import '../player/server/player_library.dart';
import 'cast_ports.dart';

class CastFileServer implements CastSource {
  CastFileServer(this.library);

  /// Where the songs and covers are (null: only background videos are handed out).
  final PlayerLibrary? library;
  HttpServer? _http;

  /// The background videos (and sounds) handed out, by the number in their address (only these can be asked for).
  final _videos = <String>[];

  /// What the TV must give with each request.
  final key = base64Url.encode(List<int>.generate(12, (_) => math.Random.secure().nextInt(256))).replaceAll('=', '');

  int get port => _http?.port ?? 0;

  @override
  Map<String, Object?> audioAt(int songId) => {'path': '/cast/audio/$songId', 'port': port, 'key': key};

  /// Where the TV gets the video at [path] from (the address part, the port and the key); only a file handed out here can be fetched.
  Map<String, Object?> bgvAt(String path) {
    var i = _videos.indexOf(path);
    if (i < 0) {
      _videos.add(path);
      i = _videos.length - 1;
    }
    return {'path': '/cast/bgv/$i', 'port': port, 'key': key};
  }

  @override
  String artAt(int songId) => '/cast/art/$songId';

  @override
  Future<int> start() async {
    _http ??= await shelf_io.serve(_handle, InternetAddress.anyIPv4, 0);
    return _http!.port;
  }

  @override
  Future<void> stop() async {
    await _http?.close(force: true);
    _http = null;
  }

  Future<Response> _handle(Request request) async {
    final segs = request.url.pathSegments;
    if (segs.length != 3 || segs[0] != 'cast' || request.url.queryParameters['k'] != key) return Response.forbidden('Not allowed.');
    final id = int.tryParse(segs[2]);
    if (id == null) return Response.notFound('No such song.');
    if (segs[1] == 'bgv') {
      if (id < 0 || id >= _videos.length) return Response.notFound('No such video.');
      final ext = _videos[id].split('.').last.toLowerCase();
      final type = switch (ext) {
        'mp3' || 'wav' || 'ogg' || 'm4a' => null,
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => videoTypeOf(_videos[id]),
      };
      return audioFileResponse(request, File(_videos[id]), type: type);
    }
    if (segs[1] == 'art') {
      final bytes = await library?.artThumbnail(id, size: 600);
      if (bytes == null) return Response.notFound('No cover.');
      return Response.ok(bytes, headers: {'content-type': imageTypeOf(bytes), 'content-length': '${bytes.length}'});
    }
    if (segs[1] != 'audio') return Response.notFound('No such thing.');
    final file = await library?.audioFileFor(id);
    if (file == null) return Response.notFound('No such song.');
    return audioFileResponse(request, file);
  }
}
