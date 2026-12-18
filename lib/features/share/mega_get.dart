/// The copy from a MEGA folder: each file is fetched (going on from where an earlier try stopped), decrypted and put in place.
/// It runs in its own isolate ([copyMega]) so the decryption of a big song pack never holds up the screen.
///
/// The link is never logged.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../karaoke/sound_tidy.dart' show builtInSources;
import '../tv/tv_copy.dart' show CopyProgress;
import 'mega_crypto.dart';
import 'mega_folder.dart';

/// How a copy ended: how many came, how many did not, and whether MEGA's free download limit stopped it.
typedef GetResult = ({int ok, int failed, bool limit});

/// A copy going on: its end, and how to stop it.
typedef GetJob = ({Future<GetResult> run, void Function() stop});

class _Limit implements Exception {}

class MegaCopier {
  MegaCopier({
    required this.root,
    required this.link,
    required this.files,
    required this.onProgress,
    required this.onTaken,
    this.api = megaApi,
    Set<String>? builtIn,
    this.every = const Duration(milliseconds: 500),
    this.retryWait = const Duration(seconds: 1),
  }) : builtIn = builtIn ?? builtInSources;

  final String root;
  final MegaLink link;
  final List<MegaFile> files;
  final void Function(CopyProgress p) onProgress;

  /// A file is in place: its place and MEGA's time for it, for the record (minus the time: a built-in sound, deleted).
  final void Function(String rel, int ts) onTaken;
  final String api;

  /// The md5s of the sounds the app has built in: such a file is not kept.
  final Set<String> builtIn;
  final Duration every;
  final Duration retryWait;

  bool _stopped = false;
  final _client = HttpClient();

  /// Stops after the piece being written (what came of the file is kept, to go on from there next time).
  void stop() => _stopped = true;

  Future<GetResult> run() async {
    final total = files.fold<int>(0, (s, f) => s + f.size);
    var done = 0, ok = 0, failed = 0, n = 0;
    var limit = false;
    var told = DateTime.fromMillisecondsSinceEpoch(0);
    void tell(String file, {bool now = false}) {
      final t = DateTime.now();
      if (!now && t.difference(told) < every) return;
      told = t;
      onProgress((done: done, total: total, file: file, n: n, of: files.length));
    }

    try {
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
          } on _Limit {
            rethrow;
          } catch (_) {
            came = false;
          }
          if (!came && !_stopped) await Future<void>.delayed(retryWait * (tries + 1));
        }
        if (_stopped && !came) break;
        done = before + f.size;
        n++;
        came ? ok++ : failed++;
        tell(f.rel, now: true);
      }
    } on _Limit {
      limit = true;
    } finally {
      _client.close(force: true);
    }
    return (ok: ok, failed: failed, limit: limit);
  }

  Future<bool> _one(MegaFile f, void Function(int bytes) got) async {
    final dest = File('$root/${f.rel}');
    await dest.parent.create(recursive: true);
    // The part is named by MEGA's time for the file: a part of an older upload is never gone on from.
    final part = File('${dest.path}.${f.ts}.part');
    _dropOldParts(dest, part);
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > f.size) {
      part.deleteSync();
      have = 0;
    }
    if (have < f.size) {
      final where = await megaCall(link, {'a': 'g', 'g': 1, 'ssl': 2, 'n': f.handle}, api: api);
      final String url;
      switch (where) {
        case MegaOk(:final value):
          if (value is! Map || value['g'] is! String) return false;
          url = value['g'] as String;
        case MegaLimit():
          throw _Limit();
        default:
          return false;
      }
      final request = await _client.getUrl(Uri.parse(url));
      if (have > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final response = await request.close();
      if (response.statusCode == 509) {
        await response.drain<void>();
        throw _Limit();
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.drain<void>();
        return false;
      }
      // The whole file came (MEGA did not take the range): it starts again.
      if (response.statusCode == 200) have = 0;
      final ctr = MegaCtr(f.key, f.iv, have);
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var written = have;
      got(written);
      try {
        await for (final piece in response) {
          sink.add(ctr.process(piece));
          written += piece.length;
          got(written);
          if (_stopped) break;
        }
      } finally {
        await sink.close();
      }
      if (_stopped) return false;
    }
    if (part.lengthSync() != f.size) return false;
    if (dest.existsSync()) dest.deleteSync();
    part.renameSync(dest.path);
    if (f.rel.startsWith('Sounds/') && builtIn.isNotEmpty && builtIn.contains(md5.convert(await dest.readAsBytes()).toString())) {
      dest.deleteSync();
      onTaken(f.rel, -f.ts);
      return true;
    }
    onTaken(f.rel, f.ts);
    return true;
  }

  void _dropOldParts(File dest, File part) {
    final name = dest.uri.pathSegments.last;
    final keep = part.uri.pathSegments.last;
    final old = RegExp('^${RegExp.escape(name)}\\.\\d+\\.part\$');
    try {
      for (final e in dest.parent.listSync()) {
        if (e is File && e.uri.pathSegments.last != keep && old.hasMatch(e.uri.pathSegments.last)) e.deleteSync();
      }
    } catch (_) {}
  }
}

typedef _Start = ({SendPort to, String root, MegaLink link, List<MegaFile> files, String api, Set<String> builtIn});

Future<void> _work(_Start s) async {
  final control = ReceivePort();
  final copier = MegaCopier(
    root: s.root,
    link: s.link,
    files: s.files,
    api: s.api,
    builtIn: s.builtIn,
    onProgress: (p) => s.to.send(('p', p)),
    onTaken: (rel, ts) => s.to.send(('t', (rel, ts))),
  );
  control.listen((_) => copier.stop());
  s.to.send(('c', control.sendPort));
  final r = await copier.run();
  control.close();
  s.to.send(('d', r));
}

/// Copies [files] of the folder [link] into [root], in its own isolate. [onProgress] and [onTaken] are called here.
GetJob copyMega({
  required String root,
  required MegaLink link,
  required List<MegaFile> files,
  required void Function(CopyProgress p) onProgress,
  required void Function(String rel, int ts) onTaken,
  String api = megaApi,
}) {
  final from = ReceivePort();
  final end = Completer<GetResult>();
  SendPort? control;
  var stopped = false;
  from.listen((m) {
    switch (m) {
      case ('c', final SendPort p):
        control = p;
        if (stopped) p.send(true);
      case ('p', final CopyProgress p):
        onProgress(p);
      case ('t', (final String rel, final int ts)):
        onTaken(rel, ts);
      case ('d', final GetResult r):
        from.close();
        if (!end.isCompleted) end.complete(r);
      case List _:
        // The isolate failed (onError sends [error, stack]).
        from.close();
        if (!end.isCompleted) end.complete((ok: 0, failed: files.length, limit: false));
    }
  });
  Isolate.spawn<_Start>(_work, (to: from.sendPort, root: root, link: link, files: files, api: api, builtIn: {...builtInSources}), onError: from.sendPort, errorsAreFatal: true)
      .catchError((Object _) {
    from.close();
    if (!end.isCompleted) end.complete((ok: 0, failed: files.length, limit: false));
    return Isolate.current;
  });
  return (
    run: end.future,
    stop: () {
      stopped = true;
      control?.send(true);
    },
  );
}
