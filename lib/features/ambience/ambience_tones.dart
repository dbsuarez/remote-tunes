/// Tones the app makes besides the binaural beats: single "Solfeggio" frequencies, isochronic pulses,
/// and the owner's own. Plain code, shared by the playing phone and the one controlling it.
library;

import 'dart:math';
import 'dart:typed_data';

import 'ambience_beats.dart';
import 'ambience_journey.dart';
import 'ambience_sbg.dart' show isSbgId;

const ambienceSolfeggioCategory = 'Solfeggio Tones';
const ambienceIsochronicCategory = 'Isochronic Tones';
const ambienceCustomToneCategory = 'Custom Tones';

/// Sound id to its frequency in Hz.
const solfeggioTones = <String, double>{
  'solfeggio-174': 174,
  'solfeggio-285': 285,
  'solfeggio-396': 396,
  'solfeggio-417': 417,
  'solfeggio-528': 528,
  'solfeggio-639': 639,
  'solfeggio-741': 741,
  'solfeggio-852': 852,
  'solfeggio-963': 963,
};

/// Sound id to how often a 200 Hz tone pulses, per second.
const isochronicTones = <String, double>{
  'iso-deep-sleep': 2,
  'iso-sleep': 6,
  'iso-relax': 10,
  'iso-focus': 18,
  'iso-high-focus': 40,
};

/// The start of the ids of the owner's own tones.
const ownTonePrefix = 'own-tone-';

/// Any sound that is a made tone: left as quiet as made, started lower, and faded in and out.
bool isAmbienceTone(String soundId) =>
    isAmbienceBeat(soundId) ||
    solfeggioTones.containsKey(soundId) ||
    isochronicTones.containsKey(soundId) ||
    soundId.startsWith(ownTonePrefix) ||
    isJourneyId(soundId) ||
    isSbgId(soundId);

enum ToneKind { pure, isochronic, binaural }

enum ToneWave { sine, square, triangle }

extension ToneKindX on ToneKind {
  String get label => switch (this) {
        ToneKind.pure => 'Single tone',
        ToneKind.isochronic => 'Isochronic',
        ToneKind.binaural => 'Binaural',
      };
}

extension ToneWaveX on ToneWave {
  String get label => switch (this) {
        ToneWave.sine => 'Sine',
        ToneWave.square => 'Square',
        ToneWave.triangle => 'Triangle',
      };
}

/// What a tone is made of. [carrier] is its pitch in whole Hz; [rate] is the pulses a second
/// (isochronic) or the difference between the ears (binaural), in steps of half a Hz.
class ToneSpec {
  const ToneSpec({this.kind = ToneKind.pure, this.carrier = 200, this.rate = 10, this.wave = ToneWave.sine});

  static const lowest = 40.0, highest = 1000.0;
  static const slowest = 0.5;

  /// The fastest rate of a kind.
  static double fastest(ToneKind kind) => kind == ToneKind.binaural ? 40 : 100;

  final ToneKind kind;
  final double carrier;
  final double rate;
  final ToneWave wave;

  /// Within what can be made, and on the steps that loop without a click.
  ToneSpec get tidy => ToneSpec(
        kind: kind,
        carrier: carrier.clamp(lowest, highest).roundToDouble(),
        rate: (rate.clamp(slowest, fastest(kind)) * 2).round() / 2,
        wave: wave,
      );

  ToneSpec copyWith({ToneKind? kind, double? carrier, double? rate, ToneWave? wave}) =>
      ToneSpec(kind: kind ?? this.kind, carrier: carrier ?? this.carrier, rate: rate ?? this.rate, wave: wave ?? this.wave).tidy;

  /// How it is kept (in place of a file name).
  String encode() => 'tone:${kind.name}:${tidy.carrier.toStringAsFixed(0)}:${tidy.rate.toStringAsFixed(1)}:${wave.name}';

  static ToneSpec? parse(String? text) {
    final p = text?.split(':');
    if (p == null || p.length != 5 || p[0] != 'tone') return null;
    final kind = ToneKind.values.where((k) => k.name == p[1]).firstOrNull;
    final wave = ToneWave.values.where((w) => w.name == p[4]).firstOrNull;
    final carrier = double.tryParse(p[2]), rate = double.tryParse(p[3]);
    if (kind == null || wave == null || carrier == null || rate == null || !carrier.isFinite || !rate.isFinite) return null;
    return ToneSpec(kind: kind, carrier: carrier, rate: rate, wave: wave).tidy;
  }

  String get describe {
    String n(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final shape = wave == ToneWave.sine ? '' : ', ${wave.label.toLowerCase()} wave';
    return switch (kind) {
      ToneKind.pure => 'A tone of ${n(carrier)} Hz$shape.',
      ToneKind.isochronic => 'A ${n(carrier)} Hz tone pulsing ${n(rate)} times a second$shape.',
      ToneKind.binaural =>
        'Left ear ${n(carrier - rate / 2)} Hz, right ear ${n(carrier + rate / 2)} Hz: a beat of ${n(rate)} Hz$shape. Use headphones.',
    };
  }
}

/// A tone as a 4-second 16-bit WAV that loops without a click: stereo for a binaural one, else mono.
Uint8List toneWav(ToneSpec spec) {
  const rate = 44100, seconds = 4;
  final s = spec.tidy;
  final channels = s.kind == ToneKind.binaural ? 2 : 1;
  // Square waves sound much louder than the others at the same height.
  final height = switch (s.wave) { ToneWave.sine => 0.25, ToneWave.square => 0.14, ToneWave.triangle => 0.3 };
  const frames = rate * seconds;
  final data = ByteData(44 + frames * channels * 2);

  void text(int at, String t) {
    for (var i = 0; i < t.length; i++) {
      data.setUint8(at + i, t.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + frames * channels * 2, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, frames * channels * 2, Endian.little);

  double wave(double hz, double t) {
    final turn = (hz * t) % 1.0;
    return switch (s.wave) {
      ToneWave.sine => sin(2 * pi * turn),
      ToneWave.square => turn < 0.5 ? 1.0 : -1.0,
      ToneWave.triangle => turn < 0.25 ? turn * 4 : (turn < 0.75 ? 2 - turn * 4 : turn * 4 - 4),
    };
  }

  // A pulse is on for the first half of its time, with soft edges so it does not click.
  final period = 1 / s.rate;
  final edge = min(0.005, period * 0.1);
  double gate(double t) {
    final into = t % period;
    final on = period / 2;
    if (into >= on) return 0;
    final fromEdge = min(into, on - into);
    return fromEdge >= edge ? 1 : 0.5 - 0.5 * cos(pi * fromEdge / edge);
  }

  for (var i = 0; i < frames; i++) {
    final t = i / rate;
    final at = 44 + i * channels * 2;
    if (s.kind == ToneKind.binaural) {
      data.setInt16(at, (wave(s.carrier - s.rate / 2, t) * height * 32767).round(), Endian.little);
      data.setInt16(at + 2, (wave(s.carrier + s.rate / 2, t) * height * 32767).round(), Endian.little);
    } else {
      final v = wave(s.carrier, t) * (s.kind == ToneKind.isochronic ? gate(t) : 1);
      data.setInt16(at, (v * height * 32767).round(), Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

/// What a built-in tone of this file is made of, or null.
ToneSpec? builtInTone(String soundId) {
  final solfeggio = solfeggioTones[soundId];
  if (solfeggio != null) return ToneSpec(carrier: solfeggio);
  final pulse = isochronicTones[soundId];
  if (pulse != null) return ToneSpec(kind: ToneKind.isochronic, rate: pulse);
  return null;
}
