# RemoteTunes Solfeggio Tones — Creation Spec

## Purpose

Add a **Tones** category to Ambience Mode. The Player generates Solfeggio tones in code, so no audio files, licensing, or downloads are needed.

Solfeggio frequencies are a set of nine tones (174, 285, 396, 417, 528, 639, 741, 852, 963 Hz) promoted for relaxation, meditation, and various wellness effects. They are real tones that can be generated in code, but the specific healing or spiritual claims attached to each frequency are not supported by solid scientific evidence.

## Rules

- Generate audio on the **Player**, not the Controller.
- Works on both speakers and headphones, unlike binaural beats which require stereo headphones.
- Keep volume low by default (about 0.3).
- Use neutral labels such as Grounding, Balance, Connection, not healing or spiritual claims.
- Do **not** make medical, spiritual, or healing claims in the UI.
- Fade in and out over 2-3 seconds to avoid clicks.
- Do not copy iDoser or other apps' proprietary tones.

## What is a Solfeggio tone

Each Solfeggio frequency is just a single pure sine wave at a fixed frequency. Unlike binaural beats, which need two slightly different tones in each ear, a Solfeggio tone is one tone played to both ears (or mono).

```text
tone = sin(2 * PI * frequency * t) * amplitude
```

## Preset table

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

## Option A: generate a WAV in Dart (recommended)

Needs no extra audio package and plays with the existing `just_audio`. The loop is 4 seconds, so frequencies that divide evenly into 4 seconds loop without a click.

```dart
import 'dart:math' as math;
import 'dart:typed_data';

Uint8List buildToneWav({
  double frequency = 528,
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
    final sample = (math.sin(2 * math.pi * frequency * t) * amplitude * 32767).round();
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
final file = File('${dir.path}/tone_528hz.wav')
  ..writeAsBytesSync(buildToneWav(frequency: 528));

final player = AudioPlayer();
await player.setFilePath(file.path);
await player.setLoopMode(LoopMode.one);
await player.setVolume(0.3);
await player.play();
```

## Option B: live generation with flutter_soloud

`flutter_soloud` can generate sine waveforms in real time. Create a sine source at the target frequency and play it directly, adjusting volume with a slider. This suits a UI where the user picks a frequency and hears it instantly, with no file generation.

## Controller command

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startTone",
    "frequency": 528
  }
}
```

Also add `stopTone` and `setToneVolume`. The tone should work as one more Ambience layer, so it can mix quietly under rain or ocean sounds and use the same sleep timer.

## UI

```text
Tones

[ Grounding ] [ Renewal ] [ Release ]
[ Change ] [ Balance ] [ Connection ]
[ Expression ] [ Intuition ] [ Unity ]

Frequency: 528 Hz
Volume: [====------]
Timer:  [ 15m ] [ 30m ] [ 45m ] [ 1h ]
```

## How it fits the app

This works as another Ambience Mode layer, just like binaural beats and rain sounds. The user can mix a tone quietly under music or ambient sounds, set a sleep timer, and control volume from the Controller. Since it's a single tone, it works on speakers as well as headphones, unlike binaural beats.

## Build steps

- [ ] Add the `buildToneWav` function (mono or stereo)
- [ ] Generate and cache one WAV per preset frequency
- [ ] Play with looping and a 2-3 second fade in/out
- [ ] Add it as an Ambience layer with volume and sleep timer
- [ ] Add Controller commands: `startTone`, `stopTone`, `setToneVolume`
- [ ] Add the tone picker UI to the Ambience screen
- [ ] Test loop point for clicks
- [ ] Test on both speakers and headphones

## Success criteria

- Each preset plays a clean, continuous tone at the exact frequency.
- Loops seamlessly with no click.
- Volume defaults low and fades in and out.
- Works alongside Ambience layers and the sleep timer.
- No medical, spiritual, or healing claims in the UI.
- Works on both speakers and headphones.
