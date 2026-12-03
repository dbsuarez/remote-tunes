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
