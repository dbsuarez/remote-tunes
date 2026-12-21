/// Copying the songs and all that goes with them from the phone to a TV, so the TV can hold a party by itself (see tv_party.dart).
/// The phone hands the files out from a small web server with a key; the TV fetches them one by one into its own RemoteTunes
/// folder, skipping those it has already, and picking up a file where it stopped.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../core/serve_file.dart';

/// Where the songs live, on a phone and on a TV alike.
const remoteTunesRoot = '/storage/emulated/0/RemoteTunes';

/// The folders a TV needs for a party of its own (the sound fonts of SF are chosen one by one).
const tvCopyFolders = ['DATA', 'MyKarMid', 'MyPacks', 'BGP', 'BGV', 'Sounds', 'Fonts', 'Vocal Numbers', 'Texts', 'MP3s'];

/// The sound fonts folder.
const tvCopySoundfonts = 'SF';

/// Every file under [folders] of [root], by its path from [root] (with `/`) and its size. Unfinished copies are left out.
Map<String, int> filesUnder(String root, Iterable<String> folders) {
  final found = <String, int>{};
  for (final f in folders) {
    final dir = Directory('$root/$f');
    if (!dir.existsSync()) continue;
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is! File || e.path.endsWith('.part')) continue;
        final rel = e.path.substring(root.length + 1).replaceAll('\\', '/');
        try {
          found[rel] = e.lengthSync();
        } catch (_) {}
      }
    } catch (_) {}
  }
  return found;
}

/// A size in words: 1.3 GB, 608 MB, 12 KB.
String sizeText(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  return '${math.max(1, (bytes / 1e3).round())} KB';
}

/// One file to copy: its number on the phone's server, where it goes under the TV's root, and its size.
typedef CopyFile = ({int i, String rel, int size});

/// The files of [phone] the TV has not got yet (not there, or of another size), of the chosen [folders] and sound fonts [fonts],
/// but not those left out one by one ([skip]: videos and pictures). Paths from the root, as in [filesUnder].
/// A file changed when both sides say when it last changed ([phoneTimes], [tvTimes], ms) and that is 2 s or more apart (an
/// older TV says no time: then only the size counts).
List<({String rel, int size})> toCopy(Map<String, int> phone, Map<String, int> tv,
        {required Set<String> folders, required Set<String> fonts, Set<String> skip = const {}, Map<String, int> phoneTimes = const {}, Map<String, int> tvTimes = const {}}) =>
    [
      for (final e in phone.entries)
        if ((folders.contains(e.key.split('/').first) || fonts.contains(e.key)) && !skip.contains(e.key) && (tv[e.key] != e.value || _changed(phoneTimes[e.key], tvTimes[e.key])))
          (rel: e.key, size: e.value),
    ];

bool _changed(int? a, int? b) => a != null && b != null && (a - b).abs() >= 2000;

/// When each file under [folders] of [root] last changed (ms), by its path from [root].
Map<String, int> timesUnder(String root, Iterable<String> folders) {
  final found = <String, int>{};
  for (final f in folders) {
    final dir = Directory('$root/$f');
    if (!dir.existsSync()) continue;
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is! File || e.path.endsWith('.part')) continue;
        try {
          found[e.path.substring(root.length + 1).replaceAll('\\', '/')] = e.lastModifiedSync().millisecondsSinceEpoch;
        } catch (_) {}
      }
    } catch (_) {}
  }
  return found;
}

/// The times another side sent (`times`: path → ms); anything else is left out.
Map<String, int> tvTimesOf(Object? times) => {
      if (times is Map)
        for (final e in times.entries)
          if (e.key is String && e.value is int) e.key as String: e.value as int,
    };

/// The folders whose files can be chosen one by one (big, and not all wanted on every TV), with what their files are called.
const tvCopyPickable = {'BGV': 'videos', 'BGP': 'pictures', 'MP3s': 'songs'};

/// The phone's side: hands out [files] (absolute paths), each by its number, only with [key]; with a [list], also what it hands
/// out (`/list`: for a phone nearby, see share_nearby_screen.dart).
class TvCopyServer {
  TvCopyServer(this.files, {this.list});

  final List<String> files;
  final Map<String, Object?> Function()? list;
  final key = base64Url.encode(List<int>.generate(12, (_) => math.Random.secure().nextInt(256))).replaceAll('=', '');
  HttpServer? _http;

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
    if (segs.length == 1 && segs[0] == 'list') {
      if (request.url.queryParameters['k'] != key) return Response.forbidden('Not allowed.');
      final l = list;
      if (l == null) return Response.notFound('No list.');
      return Response.ok(jsonEncode(l()), headers: {'content-type': 'application/json'});
    }
    if (segs.length != 2 || segs[0] != 'copy' || request.url.queryParameters['k'] != key) return Response.forbidden('Not allowed.');
    final i = int.tryParse(segs[1]);
    if (i == null || i < 0 || i >= files.length) return Response.notFound('No such file.');
    return audioFileResponse(request, File(files[i]), type: 'application/octet-stream');
  }
}

/// How a copy is going: bytes done of all, the file being fetched, and how many files are done of how many.
typedef CopyProgress = ({int done, int total, String file, int n, int of});

/// The TV's side: fetches [files] from the phone at [base] (`http://ip:port`) into [root].
class TvCopier {
  TvCopier({required this.root, required this.base, required this.key, required this.files, required this.onProgress, this.onProblem, this.modifiedOf = const {}, HttpClient? client, this.every = const Duration(milliseconds: 500)})
      : _client = client ?? HttpClient();

  final String root;
  final String base;
  final String key;
  final List<CopyFile> files;
  final void Function(CopyProgress p) onProgress;

  /// When each file last changed on the other side (ms, by its path): it is given that time here, so a later look knows it is
  /// the same file.
  final Map<String, int> modifiedOf;

  /// Why a try at a file failed (for the log): what went wrong, in a few words.
  final void Function(String file, String why)? onProblem;
  final Duration every;

  /// Why the first file that did not come failed (null: all came).
  String? firstProblem;

  void _problem(String file, String why) {
    firstProblem ??= '$file: $why';
    onProblem?.call(file, why);
  }
  final HttpClient _client;

  bool _stopped = false;
  bool get stopped => _stopped;

  /// Stops after the piece being written (what was fetched of the file is kept, to go on from there next time).
  void stop() => _stopped = true;

  /// Copies them all; how many came and how many did not.
  Future<({int ok, int failed})> run() async {
    final total = files.fold<int>(0, (s, f) => s + f.size);
    var done = 0, ok = 0, failed = 0, n = 0;
    var told = DateTime.fromMillisecondsSinceEpoch(0);
    void tell(String file, {bool now = false}) {
      final t = DateTime.now();
      if (!now && t.difference(told) < every) return;
      told = t;
      onProgress((done: done, total: total, file: file, n: n, of: files.length));
    }

    for (final f in files) {
      if (_stopped) break;
      final before = done;
      var came = false;
      for (var tries = 0; tries < 3 && !came && !_stopped; tries++) {
        done = before;
        try {
          came = await _one(f, (bytes) {
            done = before + bytes;
            tell(f.rel);
          });
        } catch (e) {
          came = false;
          _problem(f.rel, '$e');
        }
        if (!came && !_stopped) await Future<void>.delayed(Duration(seconds: tries + 1));
      }
      done = before + f.size;
      n++;
      came ? ok++ : failed++;
      tell(f.rel, now: true);
    }
    _client.close(force: true);
    return (ok: ok, failed: failed);
  }

  /// One file, from where a copy of it stopped. [got]: how much of it is here now.
  Future<bool> _one(CopyFile f, void Function(int bytes) got) async {
    final dest = File('$root/${f.rel}');
    if (dest.existsSync() && dest.lengthSync() == f.size && modifiedOf[f.rel] == null) {
      got(f.size);
      return true;
    }
    if (dest.existsSync() && dest.lengthSync() == f.size && _sameTime(dest, f.rel)) {
      got(f.size);
      return true;
    }
    await dest.parent.create(recursive: true);
    final part = File('${dest.path}.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > f.size) {
      part.deleteSync();
      have = 0;
    }
    if (have < f.size) {
      final request = await _client.getUrl(Uri.parse('$base/copy/${f.i}?k=$key'));
      if (have > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final response = await request.close();
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.drain<void>();
        _problem(f.rel, 'the phone answered ${response.statusCode}');
        return false;
      }
      // The whole file came (the phone did not take the range): it starts again.
      if (response.statusCode == 200) have = 0;
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var written = have;
      got(written);
      try {
        await for (final piece in response) {
          sink.add(piece);
          written += piece.length;
          got(written);
          if (_stopped) break;
        }
      } finally {
        await sink.close();
      }
      if (_stopped) return false;
    }
    if (part.lengthSync() != f.size) {
      _problem(f.rel, '${part.lengthSync()} of ${f.size} bytes came');
      return false;
    }
    if (dest.existsSync()) dest.deleteSync();
    part.renameSync(dest.path);
    _keepTime(dest, f.rel);
    return true;
  }

  bool _sameTime(File dest, String rel) {
    try {
      return (dest.lastModifiedSync().millisecondsSinceEpoch - modifiedOf[rel]!).abs() < 2000;
    } catch (_) {
      return false;
    }
  }

  void _keepTime(File dest, String rel) {
    final ms = modifiedOf[rel];
    if (ms == null) return;
    try {
      dest.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(ms));
    } catch (_) {
      onProblem?.call(rel, 'its time could not be set');
    }
  }
}
