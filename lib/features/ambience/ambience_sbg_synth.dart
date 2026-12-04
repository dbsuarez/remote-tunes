/// The sound of an imported SBG session, made a piece at a time (always stereo): the tones of each tone set, with the
/// pink noise, sliding from one tone set to the next as the file says. The phase of each tone carries on without a
/// break while its pitch changes, so there are no clicks. Plain code.
library;

import 'dart:math';
import 'dart:typed_data';

import 'ambience_pcm.dart';
import 'ambience_sbg.dart';

/// The sound is made at this rate: the tones of these sessions are low.
const sbgRate = 22050;

/// How loud one tone at 100% is: the same as the loudest tone of a journey, so the two sit alike.
const sbgVoiceLevel = 0.25;

/// What the pink noise filter below is turned by, so that noise at a level of 1 is as loud (by RMS) as one of these tones at
/// 100%: the filter's own RMS is about 0.195 (see [SbgSynth.measurePink]), and a tone at 100% has an RMS of 0.25 / sqrt 2.
const sbgPinkGain = 0.9075;

/// How long a change of tone set without a slide (`->`) takes, in seconds.
const sbgCrossfade = 2.0;

class _Slot {
  _Slot(this.kind0, this.c0, this.b0, this.a0, this.kind1, this.c1, this.b1, this.a1);

  final SbgKind kind0, kind1;
  final double c0, b0, a0, c1, b1, a1;
}

class _Segment {
  _Segment(this.t0, this.t1, this.ramp, this.slots, this.pink0, this.pink1);

  final double t0, t1;
  final bool ramp;
  final List<_Slot> slots;
  final double pink0, pink1;
}

class SbgSynth implements PcmSynth {
  SbgSynth(this.session, {int seed = 7}) : _random = Random(seed) {
    final points = session.points;
    var slotCount = 0;
    for (final t in session.tones.values) {
      if (t.voices.length > slotCount) slotCount = t.voices.length;
    }
    for (var i = 0; i < points.length - 1; i++) {
      final a = session.tones[points[i].tone]!, b = session.tones[points[i + 1].tone]!;
      final slots = <_Slot>[];
      for (var s = 0; s < slotCount; s++) {
        final va = s < a.voices.length ? a.voices[s] : null, vb = s < b.voices.length ? b.voices[s] : null;
        if (va == null && vb == null) continue;
        // A tone that is not in one of the two comes in from, or goes out to, silence at the same pitch.
        slots.add(_Slot(
          (va ?? vb!).kind,
          (va ?? vb!).carrier,
          (va ?? vb!).beat,
          va?.amp ?? 0,
          (vb ?? va!).kind,
          (vb ?? va!).carrier,
          (vb ?? va!).beat,
          vb?.amp ?? 0,
        ));
      }
      _segments.add(_Segment(points[i].seconds, points[i + 1].seconds, points[i].ramp, slots, a.pink, b.pink));
    }
    _carry = List.filled(slotCount * 2, 0.0);
  }

  final SbgSession session;
  final Random _random;
  final _segments = <_Segment>[];
  late final List<double> _carry; // the two phases of each slot

  // The pink noise of each ear: Paul Kellet's filter.
  final _pinkL = List.filled(7, 0.0);
  final _pinkR = List.filled(7, 0.0);

  int _at = 0;
  int _seg = 0;
  static const _twoPi = 2 * pi;

  @override
  int get channels => 2;
  @override
  int get rate => sbgRate;
  @override
  double get totalSeconds => session.totalSeconds;
  @override
  int get totalFrames => (session.totalSeconds * sbgRate).round();
  @override
  int get made => _at;
  @override
  bool get done => _at >= totalFrames;

  double _pink(List<double> b) {
    final white = _random.nextDouble() * 2 - 1;
    b[0] = 0.99886 * b[0] + white * 0.0555179;
    b[1] = 0.99332 * b[1] + white * 0.0750759;
    b[2] = 0.96900 * b[2] + white * 0.1538520;
    b[3] = 0.86650 * b[3] + white * 0.3104856;
    b[4] = 0.55000 * b[4] + white * 0.5329522;
    b[5] = -0.7616 * b[5] - white * 0.0168980;
    final out = b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + white * 0.5362;
    b[6] = white * 0.115926;
    return out * 0.11;
  }

  /// One frame of the pink noise filter on its own, at level 1 (the scale is measured with this).
  static double measurePink(int frames) {
    final s = SbgSynth(const SbgSession(name: '', notes: [], tones: {'A': SbgTone()}, points: [SbgPoint(0, 'A', false), SbgPoint(1, 'A', false)]));
    var sum = 0.0;
    for (var i = 0; i < frames; i++) {
      final v = s._pink(s._pinkL);
      sum += v * v;
    }
    return sqrt(sum / frames);
  }

  @override
  Uint8List next(int frames) {
    final n = min(frames, totalFrames - _at);
    if (n <= 0) return Uint8List(0);
    final out = ByteData(n * 4);
    for (var i = 0; i < n; i++) {
      final t = (_at + i) / sbgRate;
      // Keep the phases small, so a long session loses no precision: at fixed frames, so the sound is the same
      // whatever the size of the pieces it is made in.
      if (((_at + i) & 0xFFF) == 0) {
        for (var k = 0; k < _carry.length; k++) {
          _carry[k] %= _twoPi;
        }
      }
      while (_seg < _segments.length - 1 && t >= _segments[_seg].t1) {
        _seg++;
      }
      final s = _segments[_seg];
      final length = s.t1 - s.t0;
      // How far from this tone set to the next: a slide goes all the way along; without one the tone set is held
      // and the change is a short crossfade just before the next.
      double u;
      if (length <= 0) {
        u = 1;
      } else if (s.ramp) {
        u = ((t - s.t0) / length).clamp(0.0, 1.0);
      } else {
        final fade = min(sbgCrossfade, length);
        u = ((t - (s.t1 - fade)) / fade).clamp(0.0, 1.0);
      }
      var l = 0.0, r = 0.0;
      for (var k = 0; k < s.slots.length; k++) {
        final v = s.slots[k];
        final c = v.c0 + (v.c1 - v.c0) * u, b = v.b0 + (v.b1 - v.b0) * u, a = (v.a0 + (v.a1 - v.a0) * u) * sbgVoiceLevel;
        // The kind of the next tone set takes over when the change is more than half done.
        final kind = u < 0.5 ? v.kind0 : v.kind1;
        final p = k * 2;
        switch (kind) {
          case SbgKind.binaural:
            _carry[p] += _twoPi * (c - b / 2) / sbgRate;
            _carry[p + 1] += _twoPi * (c + b / 2) / sbgRate;
            l += sin(_carry[p]) * a;
            r += sin(_carry[p + 1]) * a;
          case SbgKind.reversed:
            _carry[p] += _twoPi * (c + b / 2) / sbgRate;
            _carry[p + 1] += _twoPi * (c - b / 2) / sbgRate;
            l += sin(_carry[p]) * a;
            r += sin(_carry[p + 1]) * a;
          case SbgKind.isochronic:
            _carry[p] += _twoPi * c / sbgRate;
            _carry[p + 1] += _twoPi * b / sbgRate;
            final x = sin(_carry[p + 1]);
            final gate = 0.5 + 0.5 * (x / sqrt(x * x + 0.02));
            final sample = sin(_carry[p]) * gate * a;
            l += sample;
            r += sample;
          case SbgKind.spin:
            // One tone that moves from one ear to the other, b times a second.
            _carry[p] += _twoPi * c / sbgRate;
            _carry[p + 1] += _twoPi * b / sbgRate;
            final pan = sin(_carry[p + 1]);
            final sample = sin(_carry[p]) * a;
            l += sample * (1 + pan) / 2;
            r += sample * (1 - pan) / 2;
        }
      }
      final pink = s.pink0 + (s.pink1 - s.pink0) * u;
      if (pink > 0) {
        l += _pink(_pinkL) * pink * sbgPinkGain;
        r += _pink(_pinkR) * pink * sbgPinkGain;
      }
      out.setInt16(i * 4, (l.clamp(-1.0, 1.0) * 32767).round(), Endian.little);
      out.setInt16(i * 4 + 2, (r.clamp(-1.0, 1.0) * 32767).round(), Endian.little);
    }
    _at += n;
    return out.buffer.asUint8List();
  }
}
