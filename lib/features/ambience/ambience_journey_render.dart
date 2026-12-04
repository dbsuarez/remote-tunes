/// Making the sound of a journey: the whole session as one WAV file, written in pieces so a long one never
/// sits in memory. The phase of each tone carries on without a break while the beat changes, so there are no
/// clicks. Phone only (files and a second isolate).
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'ambience_journey.dart';
import 'ambience_journey_synth.dart';

export 'ambience_journey_synth.dart' show journeyRate;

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
    final synth = JourneySynth(job.journey, job.tone, hz: job.hz);
    file.writeFromSync(_header(synth.totalFrames, synth.channels));
    var lastReport = -1.0;
    while (!synth.done) {
      file.writeFromSync(synth.next(journeyRate)); // one second at a time
      final progress = synth.made / synth.totalFrames;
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
