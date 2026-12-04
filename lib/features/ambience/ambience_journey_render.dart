/// Making the sound of a journey: the whole session as one WAV file, written in pieces so a long one never
/// sits in memory. The phase of each tone carries on without a break while the beat changes, so there are no
/// clicks. Phone only (files and a second isolate).
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'ambience_journey.dart';

/// The sound is made at this rate: the tones are low, so there is no use for more.
const journeyRate = 22050;

/// The size of the file a journey makes (16 bit; stereo for binaural, mono for isochronic).
int journeyFileBytes(Journey journey, JourneyTone tone) =>
    44 + (journey.totalSeconds * journeyRate).round() * (tone == JourneyTone.binaural ? 4 : 2);

/// Writes the journey as a WAV file at [path] (through a part file that is renamed when it is whole), and
/// tells how far it is, 0 to 1. A file that is there already is left as it is.
Future<void> renderJourney(Journey journey, JourneyTone tone, String path,
    {double hz = journeyDefaultHz, void Function(double progress)? onProgress}) async {
  if (await File(path).exists()) {
    onProgress?.call(1);
    return;
  }
  final part = '$path.part';
  final port = ReceivePort();
  final failed = ReceivePort();
  final isolate = await Isolate.spawn(_work, _Job(journey, tone, hz, part, port.sendPort),
      onError: failed.sendPort, onExit: port.sendPort);
  Object? error;
  var finished = false;
  final subscription = failed.listen((e) {
    error = e;
    port.close(); // ends the wait below
  });
  try {
    await for (final message in port) {
      if (message is double) {
        onProgress?.call(message);
      } else {
        // 'done', or null when the isolate has ended without it.
        finished = message == 'done';
        break;
      }
    }
  } finally {
    await subscription.cancel();
    failed.close();
    port.close();
    isolate.kill();
  }
  if (!finished || error != null) {
    try {
      await File(part).delete();
    } catch (_) {}
    throw StateError('The journey could not be made${error == null ? '' : ' ($error)'}.');
  }
  await File(part).rename(path);
}

class _Job {
  const _Job(this.journey, this.tone, this.hz, this.path, this.port);
  final Journey journey;
  final JourneyTone tone;
  final double hz;
  final String path;
  final SendPort port;
}

void _work(_Job job) {
  final file = File(job.path).openSync(mode: FileMode.write);
  try {
    final stereo = job.tone == JourneyTone.binaural;
    final channels = stereo ? 2 : 1;
    final frames = (job.journey.totalSeconds * journeyRate).round();
    file.writeFromSync(_header(frames, channels));
    const chunkFrames = journeyRate; // one second at a time
    final out = ByteData(chunkFrames * channels * 2);
    var left = 0.0, right = 0.0, pulse = 0.0; // the phase of each tone, carried on between frames
    const twoPi = 2 * pi;
    var lastReport = -1.0;
    for (var start = 0; start < frames; start += chunkFrames) {
      final n = min(chunkFrames, frames - start);
      for (var i = 0; i < n; i++) {
        final t = (start + i) / journeyRate;
        final beat = job.journey.beatAt(t);
        final gain = job.journey.volumeAt(t) * 0.5;
        if (stereo) {
          // The ears are a beat apart around the carrier; both phases carry on, so the beat can change smoothly.
          left += twoPi * (journeyCarrier - beat / 2) / journeyRate;
          right += twoPi * (journeyCarrier + beat / 2) / journeyRate;
          out.setInt16(i * 4, (sin(left) * gain * 32767).round(), Endian.little);
          out.setInt16(i * 4 + 2, (sin(right) * gain * 32767).round(), Endian.little);
        } else if (job.tone == JourneyTone.solfeggio) {
          // One steady tone: only the loudness changes.
          left += twoPi * job.hz / journeyRate;
          out.setInt16(i * 2, (sin(left) * gain * 32767).round(), Endian.little);
        } else {
          left += twoPi * journeyCarrier / journeyRate;
          pulse += twoPi * beat / journeyRate;
          // A soft-edged on and off: clear pulses, with no click where it switches.
          final s = sin(pulse);
          final gate = 0.5 + 0.5 * (s / sqrt(s * s + 0.02));
          out.setInt16(i * 2, (sin(left) * gate * gain * 32767).round(), Endian.little);
        }
      }
      // Keep the phases small, so a long session loses no precision.
      left %= twoPi;
      right %= twoPi;
      pulse %= twoPi;
      file.writeFromSync(out.buffer.asUint8List(0, n * channels * 2));
      final progress = (start + n) / frames;
      if (progress - lastReport >= 0.02 || progress >= 1) {
        lastReport = progress;
        job.port.send(progress);
      }
    }
    file.flushSync();
    job.port.send('done');
  } finally {
    file.closeSync();
  }
}

Uint8List _header(int frames, int channels) {
  final bytes = frames * channels * 2;
  final data = ByteData(44);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + bytes, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, journeyRate, Endian.little);
  data.setUint32(28, journeyRate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, bytes, Endian.little);
  return data.buffer.asUint8List();
}
