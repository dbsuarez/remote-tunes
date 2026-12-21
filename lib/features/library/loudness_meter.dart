import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'import_service.dart' show ImportProgress, ProgressCallback;

/// The loudness Replay Gain 2.0 aims for, in LUFS.
const replayGainReferenceLufs = -18.0;

/// How many dB a song measured at [lufs] is turned by, to reach [replayGainReferenceLufs]. Rounded to
/// a hundredth, like the tags in files.
double gainForLoudness(double lufs) => ((replayGainReferenceLufs - lufs) * 100).round() / 100;

/// Measures how loud a song is.
abstract class LoudnessMeter {
  /// Integrated loudness of the file in LUFS, or null when it is silent or cannot be read this way.
  Future<double?> measure(String path);
}

/// Android's own decoder does the work (see LoudnessSupport.kt); the file is only read.
class AndroidLoudnessMeter implements LoudnessMeter {
  static const _channel = MethodChannel('remotetunes/loudness');

  @override
  Future<double?> measure(String path) async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<num>('measure', {'path': path});
      return r?.toDouble();
    } catch (_) {
      return null;
    }
  }
}

class LoudnessJobResult {
  const LoudnessJobResult({required this.measured, required this.failed, required this.stopped});

  /// Songs that now have a gain.
  final int measured;

  /// Songs that could not be measured (missing file, silence, a format that cannot be decoded).
  final int failed;

  /// The job was stopped before the end.
  final bool stopped;
}

/// Measures [songs] one after the other and hands each gain to [save]. [stopped] is asked between songs.
Future<LoudnessJobResult> measureLoudness({
  required List<({int id, String path})> songs,
  required LoudnessMeter meter,
  required Future<void> Function(int id, double gainDb) save,
  ProgressCallback? onProgress,
  bool Function()? stopped,
  Future<bool> Function(String path)? exists,
}) async {
  var measured = 0;
  var failed = 0;
  var stop = false;
  for (var i = 0; i < songs.length; i++) {
    if (stopped?.call() ?? false) {
      stop = true;
      break;
    }
    final s = songs[i];
    onProgress?.call(ImportProgress(i, songs.length, p.basename(s.path)));
    try {
      if (!await (exists?.call(s.path) ?? File(s.path).exists())) {
        failed++;
        continue;
      }
      final lufs = await meter.measure(s.path);
      if (lufs == null || lufs.isNaN || lufs.isInfinite) {
        failed++;
        continue;
      }
      await save(s.id, gainForLoudness(lufs));
      measured++;
    } catch (_) {
      failed++;
    }
  }
  onProgress?.call(ImportProgress(songs.length, songs.length, null));
  return LoudnessJobResult(measured: measured, failed: failed, stopped: stop);
}

/// Measures a song the first time it plays, in the background and one at a time, so the Library evens itself out as it is
/// listened to (no long job first). Only a song on this device with no loudness yet; each is tried once a run. The gain is
/// saved where "Measure songs without tags" saves it, so it is used from the next time the song plays (and at a party).
class LoudnessAsItPlays {
  LoudnessAsItPlays({required this.meter, required this.songOf, required this.save, required this.enabled});

  final LoudnessMeter meter;

  /// The song's file and its loudness so far (null: no such song).
  final Future<({String? path, double? gainDb})?> Function(int id) songOf;
  final Future<void> Function(int id, double gainDb) save;

  /// The Player's even loudness is on.
  final bool Function() enabled;

  final _tried = <int>{};
  Future<void> _tail = Future<void>.value();

  /// The song [id] started playing.
  Future<void> started(int id) {
    if (!enabled() || !_tried.add(id)) return _tail;
    return _tail = _tail.then((_) => _measure(id));
  }

  Future<void> _measure(int id) async {
    try {
      final song = await songOf(id);
      final path = song?.path;
      if (song == null || song.gainDb != null || path == null || path.isEmpty || path.contains('://')) return;
      if (!await File(path).exists()) return;
      final lufs = await meter.measure(path);
      if (lufs == null || lufs.isNaN || lufs.isInfinite) return;
      await save(id, gainForLoudness(lufs));
    } catch (_) {
      // (A song that cannot be measured plays as it is.)
    }
  }
}
