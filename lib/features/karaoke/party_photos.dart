/// The photo collage of a party (the setting *Photo collage*, off at first): the phone or tablet showing the party takes 4
/// pictures with its front camera, spread over the song while it plays, and puts them together, 2 by 2, for the end of the
/// song. With *Keep the photos* (off at first) the collage is saved in RemoteTunes/Party photos; else it is gone once shown.
/// Never on a TV (it has no camera), and the pictures never leave the device.
library;

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../tv/tv_copy.dart' show remoteTunesRoot;
import 'camera_backdrop.dart';
import 'party_photo_store.dart' show PartyPhotoStore;

/// Where kept collages go.
const partyPhotosFolder = '$remoteTunesRoot/Party photos';

/// One picture, and whether the front camera took it (shown mirrored, as the singer saw themself).
typedef PartyShot = ({Uint8List jpg, bool front});

/// When to take [count] pictures, in ms of singing: spread evenly between [fromMs] and [toMs], never at their very ends.
List<int> shotTimes(int fromMs, int toMs, {int count = 4}) {
  final span = toMs - fromMs;
  if (span <= 0) return [for (var k = 1; k <= count; k++) fromMs + k * 1000];
  return [for (var k = 1; k <= count; k++) fromMs + (span * k / (count + 1)).round()];
}

/// The file name of a kept collage: when, who and what, with nothing a file name cannot hold.
String collageName(DateTime at, String? singer, String title) {
  String two(int n) => n.toString().padLeft(2, '0');
  final when = '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}-${two(at.minute)}-${two(at.second)}';
  final what = [if (singer != null && singer.trim().isNotEmpty) singer.trim(), title.trim()].join(' - ');
  final clean = what.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final cut = clean.length > 80 ? clean.substring(0, 80).trim() : clean;
  return cut.isEmpty ? '$when.jpg' : '$when $cut.jpg';
}

/// The pictures put together as one JPEG: 2 side by side, 3 or 4 as 2 by 2 (a dark square where one is missing), each cut to
/// 4:3 to fill its place. Null when fewer than 2 could be read. Slow: run it away from the screen (see [buildCollage]).
Uint8List? collageOf(List<PartyShot> shots, {int cellWidth = 640}) {
  final cellHeight = cellWidth * 3 ~/ 4;
  final pictures = <img.Image>[];
  for (final s in shots) {
    try {
      var p = img.decodeJpg(s.jpg);
      if (p == null) continue;
      p = img.bakeOrientation(p);
      if (s.front) p = img.flipHorizontal(p);
      // Filled, as a video set to fill: what does not fit is cut, from the middle.
      final scale = [cellWidth / p.width, cellHeight / p.height].reduce((a, b) => a > b ? a : b);
      final w = (p.width * scale).ceil(), h = (p.height * scale).ceil();
      final sized = img.copyResize(p, width: w, height: h, interpolation: img.Interpolation.average);
      pictures.add(img.copyCrop(sized, x: (w - cellWidth) ~/ 2, y: (h - cellHeight) ~/ 2, width: cellWidth, height: cellHeight));
    } catch (_) {
      // A picture that cannot be read is left out.
    }
  }
  if (pictures.length < 2) return null;
  const gap = 8;
  final cols = 2, rows = pictures.length == 2 ? 1 : 2;
  final out = img.Image(width: cols * cellWidth + (cols + 1) * gap, height: rows * cellHeight + (rows + 1) * gap);
  img.fill(out, color: img.ColorRgb8(20, 20, 26));
  for (var i = 0; i < pictures.length && i < 4; i++) {
    img.compositeImage(out, pictures[i], dstX: gap + (i % cols) * (cellWidth + gap), dstY: gap + (i ~/ cols) * (cellHeight + gap));
  }
  return img.encodeJpg(out, quality: 85);
}

/// [collageOf] on another thread, so the stage does not stutter.
Future<Uint8List?> buildCollage(List<PartyShot> shots) => compute(_collage, shots);

Uint8List? _collage(List<PartyShot> shots) => collageOf(shots);

/// Takes the pictures of one song at a time. The stage calls [begin] when a song starts to play, [tick] while it plays (with
/// how long it has played: a pause does not count) and [end] when it is over.
class PartyPhotographer {
  PartyPhotographer({Future<PartyShot?> Function()? shoot, Future<void> Function()? release, this.folder = partyPhotosFolder, DateTime Function()? now})
      : _shoot = shoot ?? _camera.shoot,
        _release = release ?? _camera.release,
        _now = now ?? DateTime.now;

  static final _camera = _PhotoCamera();

  final Future<PartyShot?> Function() _shoot;
  final Future<void> Function() _release;
  final DateTime Function() _now;

  /// Where kept collages go.
  final String folder;

  /// The name of the last collage kept in [folder] (null: none was).
  String? lastFile;

  List<int> _times = const [];
  final List<PartyShot> _shots = [];
  bool _shooting = false;
  bool _on = false;

  /// The pictures taken of the song so far.
  int get taken => _shots.length;

  /// A song starts: its pictures are taken between [fromMs] and [toMs] of singing.
  void begin(int fromMs, int toMs) {
    _times = shotTimes(fromMs, toMs);
    _shots.clear();
    _on = true;
  }

  /// The song has played [playedMs]: a picture is taken when one is due (one at a time).
  Future<void> tick(int playedMs) async {
    if (!_on || _shooting || _times.isEmpty || playedMs < _times.first) return;
    _times = _times.sublist(1);
    _shooting = true;
    try {
      final shot = await _shoot();
      if (_on && shot != null) _shots.add(shot);
    } catch (_) {
      // No picture this time.
    } finally {
      _shooting = false;
    }
  }

  /// The song is over: its collage (null: too few pictures), with [caption] done to it (the text under it), kept in [folder]
  /// when [keep] says so.
  Future<Uint8List?> end({required bool keep, String? singer, required String title, Future<Uint8List> Function(Uint8List jpg)? caption}) async {
    final shots = [..._shots];
    lastFile = null;
    stop();
    unawaited(_release().catchError((_) {}));
    if (shots.length < 2) return null;
    var jpg = await buildCollage(shots);
    if (jpg != null && caption != null) {
      try {
        jpg = await caption(jpg);
      } catch (_) {
        // Without its text, then.
      }
    }
    if (jpg != null && keep) {
      try {
        final dir = Directory(folder);
        await dir.create(recursive: true);
        final name = collageName(_now(), singer, title);
        await File('${dir.path}${Platform.pathSeparator}$name').writeAsBytes(jpg);
        lastFile = name;
      } catch (_) {
        // Not kept (no right to write there): it is still shown.
      }
    }
    return jpg;
  }

  /// Nothing more is taken (the song was stopped, or the setting turned off); what was taken is forgotten.
  void stop() {
    _on = false;
    _times = const [];
    _shots.clear();
  }

  /// The party is over: nothing more is taken and the camera is let go.
  void close() {
    stop();
    unawaited(_release().catchError((_) {}));
  }
}

/// The front camera, for pictures: the one already showing behind the words when there is one, else its own, opened for
/// the song and let go after it.
class _PhotoCamera {
  CameraController? _own;

  Future<PartyShot?> shoot() async {
    var c = CameraBackdrop.live;
    if (c == null || !c.value.isInitialized) {
      c = _own ??= await _open();
    }
    if (c == null || !c.value.isInitialized || c.value.isTakingPicture) return null;
    final file = await c.takePicture();
    final bytes = await file.readAsBytes();
    try {
      await File(file.path).delete();
    } catch (_) {}
    return (jpg: bytes, front: c.description.lensDirection == CameraLensDirection.front);
  }

  Future<CameraController?> _open() async {
    final all = await CameraBackdrop.cameras();
    if (all.isEmpty) return null;
    final cam = all.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull ?? all.first;
    final c = CameraController(cam, ResolutionPreset.medium, enableAudio: false);
    try {
      await c.initialize();
      return c;
    } catch (_) {
      await c.dispose().catchError((_) {});
      return null;
    }
  }

  Future<void> release() async {
    final c = _own;
    _own = null;
    await c?.dispose();
  }
}

/// The folder of one party's kept collages, inside [partyPhotosFolder]: when it started ("2026-12-14 20-05").
String partyFolderName(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}-${two(at.minute)}';
}

/// One collage of this party, for the guests' page, and where it is kept in [PartyPhotoBook.root] (null: it is not kept).
typedef PartyPhoto = ({int id, DateTime at, String? singer, String title, Uint8List jpg, String? file});

/// The collages guests can see and download: this party's (kept here, whether or not they are saved) and, when the host lets them,
/// the kept ones of earlier parties (a folder for each in [root]; older loose files show as one more party).
class PartyPhotoBook {
  PartyPhotoBook({this.root, this.current});

  /// Where the kept collages are (null: there are no earlier ones to show).
  String? root;

  /// This party's folder in [root] (not shown among the earlier ones).
  String? current;

  /// This party's collages kept here at most (the oldest go first).
  static const most = 60;

  final List<PartyPhoto> _now = [];
  int _next = 1;

  /// This party's collages guests can see: not those the host hid, nor kept ones deleted since (see the Party photos screen).
  /// (Worked out again only when a collage is added, or photos are hidden or deleted: the guests' page asks often.)
  List<PartyPhoto> get now {
    final v = root == null ? 0 : PartyPhotoStore.at(root!).changes.value;
    if (_shown == null || v != _version) {
      _shown = List.unmodifiable(_now.where(_seen));
      _version = v;
    }
    return _shown!;
  }

  List<PartyPhoto>? _shown;
  int _version = -1;

  bool _seen(PartyPhoto p) {
    final r = root, f = p.file;
    if (r == null || f == null) return true;
    return !_hidden(f) && File('$r/$f').existsSync();
  }

  bool _hidden(String file) => root != null && PartyPhotoStore.at(root!).isHidden(file);

  /// [file]: where it is kept in [root] (null: it is not).
  void add(Uint8List jpg, {String? singer, required String title, DateTime? at, String? file}) {
    _now.add((id: _next++, at: at ?? DateTime.now(), singer: singer, title: title, jpg: jpg, file: file));
    if (_now.length > most) _now.removeAt(0);
    _shown = null;
  }

  Uint8List? jpgOf(int id) => now.where((p) => p.id == id).firstOrNull?.jpg;

  void clear() {
    _now.clear();
    _shown = null;
  }

  static final _stamp = RegExp(r'^(\d{4})-(\d\d)-(\d\d) (\d\d)-(\d\d)(?:-(\d\d))?');

  /// The name of a kept collage without its time and ".jpg".
  static String titleOf(String file) => file.replaceFirst(_stamp, '').replaceFirst(RegExp(r'\.jpe?g$', caseSensitive: false), '').trim();

  static DateTime? _when(String name) {
    final m = _stamp.firstMatch(name);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i) ?? '0');
    return DateTime(g(1), g(2), g(3), g(4), g(5));
  }

  static bool _jpg(String name) => RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name);

  /// The earlier parties, the latest first: when it was (null: loose files from before the folders), and its collages by their
  /// path in [root] ("folder/file.jpg").
  Future<List<({DateTime? at, List<({String file, String title})> photos})>> earlier({int parties = 30, int each = 100}) async {
    final r = root;
    if (r == null) return const [];
    final dir = Directory(r);
    if (!await dir.exists()) return const [];
    final folders = <({String name, DateTime? at})>[];
    final loose = <String>[];
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (e is Directory && name != current) folders.add((name: name, at: _when(name)));
        if (e is File && _jpg(name) && !_hidden(name)) loose.add(name);
      }
    } on FileSystemException {
      return const [];
    }
    folders.sort((a, b) => b.name.compareTo(a.name));
    final out = <({DateTime? at, List<({String file, String title})> photos})>[];
    for (final f in folders.take(parties)) {
      final files = <String>[];
      try {
        await for (final e in Directory('$r/${f.name}').list(followLinks: false)) {
          final name = e.uri.pathSegments.last;
          if (e is File && _jpg(name) && !_hidden('${f.name}/$name')) files.add(name);
        }
      } on FileSystemException {
        continue;
      }
      if (files.isEmpty) continue;
      files.sort();
      out.add((at: f.at, photos: [for (final n in files.take(each)) (file: '${f.name}/$n', title: titleOf(n))]));
    }
    if (loose.isNotEmpty && out.length < parties) {
      loose.sort((a, b) => b.compareTo(a));
      out.add((at: null, photos: [for (final n in loose.take(each)) (file: n, title: titleOf(n))]));
    }
    return out;
  }

  /// A kept collage of an earlier party, by its path in [root] (null: not one of them).
  Future<Uint8List?> earlierJpg(String file) async {
    final r = root;
    final parts = file.split('/');
    if (r == null || parts.length > 2 || parts.any((p) => p.isEmpty || p == '.' || p == '..' || p.contains('\\')) || !_jpg(file)) return null;
    if (parts.length == 2 && parts.first == current) return null;
    if (_hidden(file)) return null;
    final f = File('$r/$file');
    try {
      return await f.exists() ? await f.readAsBytes() : null;
    } on FileSystemException {
      return null;
    }
  }
}
