# RemoteTunes Sound Therapy Tones — Unified Handoff Spec

## Purpose

Add three tone categories to Ambience Mode: **Binaural Beats**, **Solfeggio Tones**, and **Isochronic Tones**. All are generated in code, so no audio files, licensing, or downloads are needed.

The app uses a hybrid approach: pre-rendered WAVs for fixed presets, and real-time buffer streaming via `flutter_soloud` for the custom option where the user dials in their own settings.

## Architecture

```text
Presets (binaural, Solfeggio, isochronic)
  → pre-rendered WAV files, loaded and looped with soloud

Custom (user-defined frequency/pulse)
  → real-time buffer stream, generated on the fly
```

`flutter_soloud` supports both: it can load and play audio files, and it can stream audio data generated in real time via `setBufferStream`. The streaming path generates PCM samples in an isolate and feeds them to the engine incrementally.

## Rules (all categories)

- Generate audio on the **Player**, not the Controller.
- Binaural beats require stereo headphones. Solfeggio and isochronic work on both speakers and headphones.
- Keep volume low by default (about 0.3).
- Use neutral labels (Relax, Focus, Sleep, Balance), not medical, spiritual, or healing claims.
- Do **not** make medical, spiritual, or healing claims in the UI.
- Fade in and out over 2-3 seconds to avoid clicks.
- Do not copy iDoser or other apps' proprietary tones.
- All three work as Ambience layers, mixable under music or ambient sounds, with the same sleep timer.

## Binaural Beats

### How it works

Two pure sine tones, one per ear, that differ slightly in frequency. The perceived beat is the difference: `f_beat = |f_L - f_R|`. For example, 200 Hz in the left ear and 210 Hz in the right ear gives a 10 Hz beat. Only works with stereo headphones.

```text
left  = carrier - beat / 2
right = carrier + beat / 2
```

Default carrier: 200 Hz.

### Preset table (200 Hz carrier)

| Preset (neutral name) | Beat | Left Hz | Right Hz |
|---|---|---|---|
| Deep Sleep | 0.5 Hz | 199.75 | 200.25 |
| Sleep | 1.5 Hz | 199.25 | 200.75 |
| Relaxation | 2.5 Hz | 198.75 | 201.25 |
| Calm | 3.5 Hz | 198.25 | 201.75 |
| Meditation | 4.5 Hz | 197.75 | 202.25 |
| Intuition | 5.5 Hz | 197.25 | 202.75 |
| Creativity | 7.5 Hz | 196.25 | 203.75 |
| Focus | 8 Hz | 196 | 204 |
| Alert | 10.5 Hz | 194.75 | 205.25 |

### WAV generation (stereo)

```dart
Uint8List buildBinauralWav({
  double carrier = 200,
  double beat = 10,
  int seconds = 4,
  int sampleRate = 44100,
  double amplitude = 0.25,
}) {
  final fL = carrier - beat / 2;
  final fR = carrier + beat / 2;
  final frames = sampleRate * seconds;
  final dataSize = frames * 2 * 2;
  final bd = ByteData(44 + dataSize);
  // ... WAV header setup (same as standard) ...
  var o = 44;
  for (var i = 0; i < frames; i++) {
    final t = i / sampleRate;
    final l = math.sin(2 * math.pi * fL * t) * amplitude;
    final r = math.sin(2 * math.pi * fR * t) * amplitude;
    bd.setInt16(o, (l * 32767).round(), Endian.little);
    bd.setInt16(o + 2, (r * 32767).round(), Endian.little);
    o += 4;
  }
  return bd.buffer.asUint8List();
}
```

## Solfeggio Tones

### How it works

Each Solfeggio frequency is a single pure sine wave at a fixed frequency. Unlike binaural beats, it's one tone played to both ears (or mono), so it works on speakers as well as headphones.

```text
tone = sin(2 * PI * frequency * t) * amplitude
```

### Preset table

| Preset (neutral name) | Frequency |
|---|---|
| Grounding | 174 Hz |
| Renewal | 285 Hz |
| Release | 396 Hz |
| Change | 417 Hz |
| Balance | 528 Hz |
| Connection | 639 Hz |
| Expression | 741 Hz |
| Intuition | 852 Hz |
| Unity | 963 Hz |

### WAV generation (mono or stereo)

```dart
Uint8List buildToneWav({
  double frequency = 528,
  int seconds = 4,
  int sampleRate = 44100,
  double amplitude = 0.25,
  bool stereo = false,
}) {
  final channels = stereo ? 2 : 1;
  final frames = sampleRate * seconds;
  final dataSize = frames * channels * 2;
  final bd = ByteData(44 + dataSize);
  // ... WAV header setup (same as standard) ...
  var o = 44;
  for (var i = 0; i < frames; i++) {
    final t = i / sampleRate;
    final sample = (math.sin(2 * math.pi * frequency * t) * amplitude * 32767).round();
    bd.setInt16(o, sample, Endian.little);
    if (stereo) bd.setInt16(o + 2, sample, Endian.little);
    o += channels * 2;
  }
  return bd.buffer.asUint8List();
}
```

## Isochronic Tones

### How it works

A single tone that switches on and off at a steady rate, creating a clear rhythmic pulse. The pulse is amplitude modulation: the sound's volume goes from full to zero and back, in a sharp, regular pattern. Works on speakers as well as headphones.

```text
sample = sin(2 * PI * carrier * t) * pulse(pulseRate * t)
```

The carrier frequency (the pitch, like 200 Hz) is separate from the pulse rate (how fast it turns on and off, like 10 Hz). The pulse function is typically a square wave or smoothed pulse.

### Preset table

| Preset (neutral name) | Pulse rate | Claimed effect | Evidence |
|---|---|---|---|
| Deep Sleep | 0.5-4 Hz | Deep sleep | Weak, mostly anecdotal |
| Sleep | 4-8 Hz | Meditation, relaxation | Some small studies |
| Relax | 8-12 Hz | Calm, relaxed focus | One study found 10 Hz reduced anxiety |
| Focus | 12-30 Hz | Alertness, concentration | One small study on alertness |
| High Focus | 30-100 Hz | High focus, processing | Limited research |

### WAV generation (mono or stereo)

```dart
Uint8List buildIsochronicWav({
  double carrier = 200,
  double pulseRate = 10,
  int seconds = 4,
  int sampleRate = 44100,
  double amplitude = 0.25,
  bool stereo = false,
}) {
  final channels = stereo ? 2 : 1;
  final frames = sampleRate * seconds;
  final dataSize = frames * channels * 2;
  final bd = ByteData(44 + dataSize);
  // ... WAV header setup (same as standard) ...
  var o = 44;
  for (var i = 0; i < frames; i++) {
    final t = i / sampleRate;
    final carrierSample = math.sin(2 * math.pi * carrier * t);
    final pulse = (math.sin(2 * math.pi * pulseRate * t) > 0) ? 1.0 : 0.0;
    final sample = (carrierSample * pulse * amplitude * 32767).round();
    bd.setInt16(o, sample, Endian.little);
    if (stereo) bd.setInt16(o + 2, sample, Endian.little);
    o += channels * 2;
  }
  return bd.buffer.asUint8List();
}
```

## Custom Mode (all categories)

For the custom option, use `setBufferStream` with a generator function that produces samples based on the user's chosen frequency and pulse rate. The stream generates PCM samples in an isolate and feeds them to the engine incrementally.

```dart
final stream = SoLoud.instance.setBufferStream(
  bufferingType: BufferingType.released,
  sampleRate: 44100,
  channels: Channels.mono, // or stereo for binaural
  format: BufferType.s16le,
);

// Generator function (runs in an isolate)
double generateSample(double t, double carrier, double pulseRate, String type) {
  final carrierSample = math.sin(2 * math.pi * carrier * t);
  if (type == 'isochronic') {
    final pulse = (math.sin(2 * math.pi * pulseRate * t) > 0) ? 1.0 : 0.0;
    return carrierSample * pulse;
  }
  return carrierSample; // Solfeggio (no pulse)
}
```

For binaural custom mode, generate two channels with different frequencies (left = carrier - beat/2, right = carrier + beat/2).

## UI

```text
Ambience Mode

[ Binaural ] [ Solfeggio ] [ Isochronic ] [ Custom ]

Custom
Carrier: [====----] 200 Hz
Pulse:   [======--] 10 Hz   (isochronic only)
Type:    [ Sine ] [ Square ] [ Triangle ]
Volume:  [====------]
Timer:   [ 15m ] [ 30m ] [ 45m ] [ 1h ]

[ Save Preset ]  [ Play ]
```

## Controller commands

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startTone",
    "category": "binaural|solfeggio|isochronic|custom",
    "carrier": 200,
    "beat": 10,       // binaural only
    "pulseRate": 10,  // isochronic only
    "type": "sine|square|triangle"  // custom only
  }
}
```

Also add `stopTone` and `setToneVolume`. The tone should work as one more Ambience layer, so it can mix quietly under rain or ocean sounds and use the same sleep timer.

## Build steps

- [ ] Pre-render and cache WAVs for all fixed presets (binaural, Solfeggio, isochronic)
- [ ] Load and loop presets with `soloud.loadFile` and `soloud.play`
- [ ] Add `setBufferStream` setup for the custom path
- [ ] Write a generator function for sine, binaural (two channels), and isochronic (pulse envelope)
- [ ] Add sliders for carrier frequency and pulse rate in the Custom tab
- [ ] Add a waveform type picker (sine, square, triangle)
- [ ] Add `startTone`, `stopTone`, `setToneVolume` Controller commands
- [ ] Add the tone picker UI to the Ambience screen
- [ ] Test loop point for clicks
- [ ] Test custom generation for glitches, latency, and battery on both phones
- [ ] Optionally add "Save Preset" to store custom settings

## Success criteria

- Presets play instantly with no CPU spike.
- Custom mode lets the user dial in any frequency/pulse rate and hear it immediately.
- No audio glitches or dropouts during custom playback.
- Battery impact is acceptable on both Infinix phones.
- Works alongside other Ambience layers and the sleep timer.
- No medical, spiritual, or healing claims in the UI.
- Binaural requires headphones; Solfeggio and isochronic work on both.
- Loops seamlessly with no click.
- Volume defaults low and fades in and out.
