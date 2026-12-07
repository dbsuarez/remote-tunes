/// This phone as a small web site for a computer on the same Wi-Fi: it serves the web player itself, and
/// the songs, covers and words of this phone's library. The sound plays on the computer. A browser gets
/// at the music only after typing the six digits shown on the phone.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/protocol/library_models.dart';
import '../../core/serve_file.dart';
import '../player/server/player_library.dart';

/// The files of the web player carried inside the app.
abstract class WebFiles {
  /// The file at [path] (`index.html`, `main.dart.js`, ...), or null if there is none.
  Future<Uint8List?> read(String path);
}

class ComputerServer {
  ComputerServer({required this.library, required this.web, required this.name, this.wantedPort = defaultPort, this.onCode, this.onControl, this.onSpeaker, this.cloudReady, this.cloud, math.Random? random})
      : _random = random ?? math.Random.secure() {
    code = _newCode();
    _key = base64Url.encode(List<int>.generate(24, (_) => _random.nextInt(256)));
  }

  /// The same each time, so the address can be bookmarked.
  static const defaultPort = 8737;

  /// Wrong digits allowed before they are changed.
  static const maxTries = 5;

  final PlayerLibrary library;
  final WebFiles web;

  /// What the page calls this phone.
  final String name;
  final int wantedPort;

  /// The digits were changed (the screen shows the new ones).
  final void Function()? onCode;

  /// A paired computer opened the line that controls this phone (and reads its library as it goes).
  final void Function(WebSocketChannel channel)? onControl;

  /// Whether this phone has a Cloud Library, and its address and list of songs for the page to play.
  final Future<bool> Function()? cloudReady;
  final Future<Map<String, Object?>?> Function()? cloud;

  /// A paired computer offers to be this phone's speaker.
  final void Function(WebSocketChannel channel)? onSpeaker;

  final math.Random _random;
  HttpServer? _http;
  late final String _key;
  late String code;
  int _wrong = 0;

  static const _cookie = 'rt_key';

  int get port => _http?.port ?? 0;

  String _newCode() => List.generate(6, (_) => _random.nextInt(10)).join();

  Future<int> start() async {
    if (_http == null) {
      try {
        _http = await shelf_io.serve(handle, InternetAddress.anyIPv4, wantedPort);
      } on SocketException {
        _http = await shelf_io.serve(handle, InternetAddress.anyIPv4, 0);
      }
    }
    return _http!.port;
  }

  Future<void> stop() async {
    await _http?.close(force: true);
    _http = null;
  }

  Future<Response> handle(Request request) async {
    final segments = request.url.pathSegments;
    try {
      if (segments.isNotEmpty && segments.first == 'phone') return await _phone(request, segments.sublist(1));
      if (request.method != 'GET' && request.method != 'HEAD') return Response(405);
      return await _page(request.url.path);
    } on HijackException {
      rethrow; // how a web socket takes the connection over
    } catch (_) {
      return Response.internalServerError(body: 'The phone could not answer that.');
    }
  }

  // --- the web player itself

  Future<Response> _page(String path) async {
    final file = path.isEmpty ? 'index.html' : path;
    if (file.contains('..')) return Response.notFound('No such page.');
    final bytes = await web.read(file);
    if (bytes == null) return Response.notFound('No such page.');
    final dot = file.lastIndexOf('.');
    final type = switch (dot < 0 ? '' : file.substring(dot + 1)) {
      'html' => 'text/html; charset=utf-8',
      'js' || 'mjs' => 'text/javascript; charset=utf-8',
      'json' => 'application/json; charset=utf-8',
      'wasm' => 'application/wasm',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'ttf' => 'font/ttf',
      'otf' => 'font/otf',
      _ => 'application/octet-stream',
    };
    // Not kept by the browser: after an update of the app the page must be the new one.
    return Response.ok(bytes, headers: {'content-type': type, 'content-length': '${bytes.length}', 'cache-control': 'no-store'});
  }

  // --- the music

  static Response _json(Object body, {int status = 200, Map<String, String> headers = const {}}) =>
      Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...headers});

  bool _paired(Request request) {
    for (final part in (request.headers['cookie'] ?? '').split(';')) {
      final eq = part.indexOf('=');
      if (eq > 0 && part.substring(0, eq).trim() == _cookie && part.substring(eq + 1).trim() == _key) return true;
    }
    return false;
  }

  Future<Response> _phone(Request request, List<String> path) async {
    final what = path.isEmpty ? '' : path.first;
    if (what == 'hello') return _json({'app': 'remotetunes', 'name': name, 'paired': _paired(request), 'cloud': await _hasCloud()});
    if (what == 'pair' && request.method == 'POST') return _pair(request);
    if (!_paired(request)) return _json({'error': 'Type the digits shown on the phone.'}, status: 401);
    if (request.method != 'GET' && request.method != 'HEAD') return Response(405);
    if (what == 'control') return _socket(request, onControl);
    if (what == 'speaker') return _socket(request, onSpeaker);
    if (what == 'library') return _json(await _catalog());
    if (what == 'cloud') {
      final found = await cloud?.call();
      return found == null ? Response.notFound('No Cloud Library.') : _json(found);
    }
    final id = path.length == 2 ? int.tryParse(path[1]) : null;
    if (id == null) return Response.notFound('No such thing.');
    switch (what) {
      case 'audio':
        final file = await library.audioFileFor(id);
        return file == null ? Response.notFound('No such song.') : audioFileResponse(request, file);
      case 'art':
        final bytes = await library.artThumbnail(id, size: 400);
        if (bytes == null) return Response.notFound('No cover.');
        return Response.ok(bytes, headers: {'content-type': imageTypeOf(bytes), 'content-length': '${bytes.length}', 'cache-control': 'private, max-age=3600'});
      case 'lyrics':
        return _json((await library.lyrics(id)).toJson());
    }
    return Response.notFound('No such thing.');
  }

  Future<bool> _hasCloud() async {
    try {
      return await cloudReady?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Response> _socket(Request request, void Function(WebSocketChannel)? take) async {
    // Only from the page this server itself handed out, not from another site open in the same browser.
    final origin = Uri.tryParse(request.headers['origin'] ?? '');
    if (take == null || (origin != null && origin.hasAuthority && origin.authority != request.headers['host'])) {
      return Response.forbidden('Not allowed.');
    }
    // The pings notice a computer that went to sleep: the browser answers them even from a tab that is hidden.
    return await webSocketHandler((WebSocketChannel channel, String? _) => take(channel), pingInterval: const Duration(seconds: 10))(request);
  }

  Future<Response> _pair(Request request) async {
    String given = '';
    try {
      final body = jsonDecode(await request.readAsString());
      if (body is Map && body['code'] is String) given = (body['code'] as String).trim();
    } catch (_) {}
    // A pause on every try, so the digits cannot be guessed by trying them all.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (given != code) {
      if (++_wrong >= maxTries) {
        _wrong = 0;
        code = _newCode();
        onCode?.call();
        return _json({'error': 'Wrong too many times: the phone now shows new digits.'}, status: 403);
      }
      return _json({'error': 'Those are not the digits on the phone.'}, status: 403);
    }
    _wrong = 0;
    return _json({'ok': true}, headers: {'set-cookie': '$_cookie=$_key; Path=/; HttpOnly; SameSite=Strict; Max-Age=43200'});
  }

  /// Every song and playlist, in the shape of the Cloud Library's list, so the web player reads both alike.
  Future<Map<String, Object?>> _catalog() async {
    Future<List<T>> all<T>(Future<LibraryPage<T>> Function(int offset) page) async {
      final out = <T>[];
      while (true) {
        final p = await page(out.length);
        out.addAll(p.items);
        if (p.items.isEmpty || out.length >= p.total) return out;
      }
    }

    final songs = await all<RemoteSong>((o) => library.songs(offset: o, limit: 200));
    final lists = await all<RemotePlaylist>((o) => library.playlists(offset: o, limit: 200));
    final known = {for (final s in songs) s.id};
    final extra = <RemoteSong>[];
    final playlists = <Map<String, Object?>>[];
    for (final list in lists) {
      final inside = await all<RemoteSong>((o) => library.songs(playlistId: list.id, offset: o, limit: 200));
      // A song of a playlist that is not in the plain list (an audiobook, say) goes along.
      for (final s in inside) {
        if (known.add(s.id)) extra.add(s);
      }
      playlists.add({'id': '${list.id}', 'name': list.name, 'songs': [for (final s in inside) '${s.id}']});
    }
    return {
      'version': 1,
      'songs': [
        // A song whose file is gone could only fail.
        for (final s in [...songs, ...extra].where((s) => s.available))
          {
            'id': '${s.id}',
            'title': s.title,
            'artist': s.artist,
            'album': s.album,
            if (s.trackNumber != null) 'track': s.trackNumber,
            'duration': s.durationSeconds,
            'audio': 'audio/${s.id}',
            'art': 'art/${s.id}',
          },
      ],
      'playlists': playlists,
    };
  }
}
