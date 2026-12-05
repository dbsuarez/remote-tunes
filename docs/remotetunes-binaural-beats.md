# RemoteTunes Binaural Beats — Creation Spec

## Purpose

Add a **Binaural Beats** category to Ambience Mode. The Player generates the tones in code, so no audio files, licensing, or downloads are needed.

Binaural beats are two pure sine tones, one per ear, that differ slightly in frequency. The perceived beat is the difference: `f_beat = |f_L - f_R|`. For example, 200 Hz in the left ear and 210 Hz in the right ear gives a 10 Hz beat. They only work with stereo headphones, because each ear must receive its own frequency.

## Rules

- Generate audio on the **Player**, not the Controller.
- Require stereo headphones. Show a notice, and do not offer binaural mode on speaker output.
- Keep volume low by default (about 0.4). The frequency difference matters, not loudness.
- Use neutral labels such as Relaxation, Focus, Sleep, Meditation.
- Do **not** make medical or treatment claims. Avoid names like Headache or Anxiety.
- Do not copy iDoser or other apps' proprietary "doses".
- Fade in and out over 2-3 seconds to avoid clicks.

## Formula

```text
left  = carrier - beat / 2
right = carrier + beat / 2
```

Default carrier: 200 Hz.

## Preset table (200 Hz carrier)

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

## Option A: generate a stereo WAV (recommended)

Needs no extra audio package and plays with the existing `just_audio`. The loop is 4 seconds, so beats in multiples of 0.5 Hz complete a whole number of cycles in each ear and loop without a click.

```dart
import 'dart:math' as math;
import 'dart:typed_data';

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
  final dataSize = frames * 2 * 2; // stereo, 16-bit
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
  bd.setUint16(22, 2, Endian.little);
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 4, Endian.little);
  bd.setUint16(32, 4, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  str(36, 'data');
  bd.setUint32(40, dataSize, Endian.little);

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

Playback:

```dart
final dir = await getTemporaryDirectory(); // path_provider
final file = File('${dir.path}/binaural_10hz.wav')
  ..writeAsBytesSync(buildBinauralWav(carrier: 200, beat: 10));

final player = AudioPlayer();
await player.setFilePath(file.path);
await player.setLoopMode(LoopMode.one);
await player.setVolume(0.4);
await player.play();
```

If `just_audio` leaves a small gap at the loop point on some devices, play the file through the Ambience engine (`flutter_soloud`) with looping enabled.

## Option B: live generation with flutter_soloud

`flutter_soloud` can generate sine waveforms in real time. Create two sine sources, pan one hard left and one hard right, and set each frequency. Check the package's waveform docs for the exact pan and frequency calls before relying on this. Use it if the beat frequency should change live with a slider.

## Controller command

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startBinaural",
    "carrier": 200,
    "beat": 10
  }
}
```

Also add `stopBinaural` and `setBinauralVolume`. The binaural layer should work as one more Ambience layer, so it can mix quietly under rain or ocean sounds and use the same sleep timer.

## UI

```text
Binaural Beats

Use stereo headphones.

[ Deep Sleep ] [ Sleep ] [ Relaxation ]
[ Calm ] [ Meditation ] [ Creativity ]
[ Focus ] [ Alert ]

Carrier: 200 Hz   Beat: 10 Hz
Volume: [====------]
Timer:  [ 15m ] [ 30m ] [ 45m ] [ 1h ]
```

## Build steps

- [ ] Add the `buildBinauralWav` function
- [ ] Generate and cache one WAV per preset
- [ ] Play with looping and a 2-3 second fade
- [ ] Detect headphones and show the notice
- [ ] Add `startBinaural`, `stopBinaural`, `setBinauralVolume` commands
- [ ] Add it as an Ambience layer that works with the sleep timer
- [ ] Test the loop point for clicks
- [ ] Test with real stereo headphones

## Success criteria

- Left and right channels carry different frequencies, checked with headphones.
- Loops are seamless.
- Volume defaults low and fades in and out.
- No medical claims appear in the UI.
- Works alongside Ambience layers and the sleep timer.
