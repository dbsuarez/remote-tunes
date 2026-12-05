# RemoteTunes Isochronic Tones — Creation Spec

## Purpose

Add an **Isochronic Tones** category to Ambience Mode. The Player generates isochronic tones in code, so no audio files, licensing, or downloads are needed.

Isochronic tones are a single tone that switches on and off at a steady rate, creating a clear rhythmic pulse. Unlike binaural beats, the pulse is physically in the audio, so they work on speakers as well as headphones.

## Rules

- Generate audio on the **Player**, not the Controller.
- Works on both speakers and headphones, unlike binaural beats which require stereo headphones.
- Keep volume low by default (about 0.3).
- Use neutral labels such as Relax, Focus, Sleep, not medical or treatment claims.
- Do **not** make medical, spiritual, or healing claims in the UI.
- Fade in and out over 2-3 seconds to avoid clicks.
- Do not copy iDoser or other apps' proprietary tones.

## How isochronic tones work

A tone (say 200 Hz) is turned on and off at a set rate. A 10 Hz isochronic tone pulses 10 times per second. The pulse is amplitude modulation: the sound's volume goes from full to zero and back, in a sharp, regular pattern.

```text
tone on  →  tone off  →  tone on  →  tone off
  10 times per second for a 10 Hz pulse
```

The carrier frequency (the pitch, like 200 Hz) is separate from the pulse rate (how fast it turns on and off, like 10 Hz).

## Formula

```text
sample = sin(2 * PI * carrier * t) * pulse(pulseRate * t)
```

The pulse function is typically a square wave or smoothed pulse, so the sound clearly starts and stops rather than fading smoothly.

## Preset table

| Preset (neutral name) | Pulse rate | Claimed effect | Evidence |
|---|---|---|---|
| Deep Sleep | 0.5-4 Hz | Deep sleep | Weak, mostly anecdotal |
| Sleep | 4-8 Hz | Meditation, relaxation | Some small studies |
| Relax | 8-12 Hz | Calm, relaxed focus | One study found 10 Hz reduced anxiety |
| Focus | 12-30 Hz | Alertness, concentration | One small study on alertness |
| High Focus | 30-100 Hz | High focus, processing | Limited research |

## Option A: generate a WAV in Dart (recommended)

Needs no extra audio package and plays with the existing `just_audio`. The loop is 4 seconds, so pulse rates that divide evenly into 4 seconds loop without a click.

```dart
import 'dart:math' as math;
import 'dart:typed_data';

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
  final dataSize = frames * channels * 2; // 16-bit
  final bd = ByteData(44 + dataSize);

  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      bd.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  bd.setUint32(4, 36 + dataSize, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, channels, Endian.little);
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * channels * 2, Endian.little);
  bd.setUint16(32, channels * 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  str(36, 'data');
  bd.setUint32(40, dataSize, Endian.little);

  var o = 44;
  for (var i = 0; i < frames; i++) {
    final t = i / sampleRate;
    final carrierSample = math.sin(2 * math.pi * carrier * t);
    // Square wave pulse: 1 for first half of cycle, 0 for second half
    final pulse = (math.sin(2 * math.pi * pulseRate * t) > 0) ? 1.0 : 0.0;
    final sample = (carrierSample * pulse * amplitude * 32767).round();
    bd.setInt16(o, sample, Endian.little);
    if (stereo) bd.setInt16(o + 2, sample, Endian.little);
    o += channels * 2;
  }
  return bd.buffer.asUint8List();
}
```

Playback:

```dart
final dir = await getTemporaryDirectory(); // path_provider
final file = File('${dir.path}/iso_10hz.wav')
  ..writeAsBytesSync(buildIsochronicWav(carrier: 200, pulseRate: 10));

final player = AudioPlayer();
await player.setFilePath(file.path);
await player.setLoopMode(LoopMode.one);
await player.setVolume(0.3);
await player.play();
```

## Option B: live generation with flutter_soloud

`flutter_soloud` can generate sine waveforms in real time. Create a sine source at the carrier frequency and apply a pulse envelope at the pulse rate, playing it directly. This suits a UI where the user picks a pulse rate and hears it instantly, with no file generation.

## Controller command

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startIsochronic",
    "carrier": 200,
    "pulseRate": 10
  }
}
```

Also add `stopIsochronic` and `setIsochronicVolume`. The tone should work as one more Ambience layer, so it can mix quietly under rain or ocean sounds and use the same sleep timer.

## UI

```text
Isochronic Tones

[ Deep Sleep ] [ Sleep ] [ Relax ]
[ Focus ] [ High Focus ]

Carrier: 200 Hz   Pulse: 10 Hz
Volume: [====------]
Timer:  [ 15m ] [ 30m ] [ 45m ] [ 1h ]
```

## How it fits the app

This works as another Ambience Mode layer, just like binaural beats, Solfeggio tones, and rain sounds. The user can mix a tone quietly under music or ambient sounds, set a sleep timer, and control volume from the Controller. Since the pulse is physically in the audio, it works on speakers as well as headphones, unlike binaural beats.

## Build steps

- [ ] Add the `buildIsochronicWav` function (mono or stereo)
- [ ] Generate and cache one WAV per preset pulse rate
- [ ] Play with looping and a 2-3 second fade in/out
- [ ] Add it as an Ambience layer with volume and sleep timer
- [ ] Add Controller commands: `startIsochronic`, `stopIsochronic`, `setIsochronicVolume`
- [ ] Add the tone picker UI to the Ambience screen
- [ ] Test loop point for clicks
- [ ] Test on both speakers and headphones
- [ ] Test that the pulse is audible and distinct (not too fast or too slow)

## Success criteria

- Each preset plays a clean, pulsing tone at the exact carrier and pulse rate.
- Loops seamlessly with no click.
- Volume defaults low and fades in and out.
- Works alongside Ambience layers and the sleep timer.
- No medical, spiritual, or healing claims in the UI.
- Works on both speakers and headphones.
- Pulse is clearly audible and distinct, not a smooth fade.
