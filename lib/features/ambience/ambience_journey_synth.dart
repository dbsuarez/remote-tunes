/// The sound of a journey, made a piece at a time: the same maths whether it is written to a file (see
/// `ambience_journey_render.dart`) or fed to the speaker as it plays. The phase of each tone carries on
/// without a break while the beat changes, so there are no clicks. Plain code.
library;

import 'dart:math';
import 'dart:typed_data';

import 'ambience_journey.dart';
import 'ambience_pcm.dart';

/// The sound is made at this rate: the tones are low, so there is no use for more.
const journeyRate = 22050;

/// A journey's sound, as 16-bit samples (stereo for binaural, otherwise mono), to be read from the start in pieces.
class JourneySynth implements PcmSynth {
  JourneySynth(this.journey, this.tone, {this.hz = journeyDefaultHz});

  final Journey journey;
  final JourneyTone tone;
  final double hz;

  @override
  int get channels => tone == JourneyTone.binaural ? 2 : 1;
  @override
  int get rate => journeyRate;
  @override
  double get totalSeconds => journey.totalSeconds;

  /// How many frames the whole sound has.
  @override
  int get totalFrames => (journey.totalSeconds * journeyRate).round();

  int _at = 0;
  double _left = 0, _right = 0, _pulse = 0; // the phase of each tone, carried on between frames
  static const _twoPi = 2 * pi;

  /// How many frames have been made.
  @override
  int get made => _at;
  @override
  bool get done => _at >= totalFrames;

  /// The next [frames] frames (fewer at the end), as little-endian 16-bit samples.
  @override
  Uint8List next(int frames) {
    final n = min(frames, totalFrames - _at);
    if (n <= 0) return Uint8List(0);
    final out = ByteData(n * channels * 2);
    for (var i = 0; i < n; i++) {
      final t = (_at + i) / journeyRate;
      final beat = journey.beatAt(t);
      final gain = journey.volumeAt(t) * 0.5;
      switch (tone) {
        case JourneyTone.binaural:
          // The ears are a beat apart around the carrier; both phases carry on, so the beat can change smoothly.
          _left += _twoPi * (journeyCarrier - beat / 2) / journeyRate;
          _right += _twoPi * (journeyCarrier + beat / 2) / journeyRate;
          out.setInt16(i * 4, (sin(_left) * gain * 32767).round(), Endian.little);
          out.setInt16(i * 4 + 2, (sin(_right) * gain * 32767).round(), Endian.little);
        case JourneyTone.solfeggio:
          // One steady tone: only the loudness changes.
          _left += _twoPi * hz / journeyRate;
          out.setInt16(i * 2, (sin(_left) * gain * 32767).round(), Endian.little);
        case JourneyTone.isochronic:
          _left += _twoPi * journeyCarrier / journeyRate;
          _pulse += _twoPi * beat / journeyRate;
          // A soft-edged on and off: clear pulses, with no click where it switches.
          final s = sin(_pulse);
          final gate = 0.5 + 0.5 * (s / sqrt(s * s + 0.02));
          out.setInt16(i * 2, (sin(_left) * gate * gain * 32767).round(), Endian.little);
      }
    }
    _at += n;
    // Keep the phases small, so a long session loses no precision.
    _left %= _twoPi;
    _right %= _twoPi;
    _pulse %= _twoPi;
    return out.buffer.asUint8List();
  }
}
