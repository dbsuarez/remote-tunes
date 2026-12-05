# RemoteTunes Ambience Mode — Sound Sources & Specification

## Purpose

Add **Ambience Mode** to RemoteTunes as a new Player feature.

Ambience Mode lets the user play multiple relaxing sound layers at the same time, such as rain, thunder, campfire, ocean waves, birds, wind, white noise, and brown noise. Each layer has its own volume control. Presets combine several sounds into a ready-made atmosphere.

This is separate from normal music playback. It should not use the existing music queue.

```text
Ambience Mode

Rain            [=========---] 60%
Thunder         [==----------] 25%
Campfire        [=======-----] 70%
Birds           [==----------] 20%

Preset: Rainy Night
Timer: 45 minutes

[ Start Ambience ] [ Stop ]
```

## Core idea

The Player plays several short, seamlessly loopable sound files simultaneously.

```text
Controller phone
   |
   | Start Ambience / change volume / stop
   v
Player phone
   |
   | Plays multiple looping sound layers
   v
Speaker
```

The Controller controls the Ambience session. The Player performs the actual audio mixing and playback.

## What stays unchanged

| Existing feature | Change |
|---|---|
| Music playback | None |
| Local MP3 library | None |
| Queue | None |
| Remote control | Add Ambience commands |
| Supabase Realtime | Reuse existing transport |
| Cloud Library | None |
| Audio visualizer | Optional future integration |

## Recommended audio engine

Use **`flutter_soloud`** for Ambience Mode.

Why:

- Designed for low-latency audio playback
- Can handle multiple simultaneous sounds
- Suitable for sound effects and background audio
- Documented by Flutter for playing sound effects and background music

Keep `just_audio` for normal music playback. Do not force Ambience sounds into the music queue or replace the existing music player.

```text
Music playback: just_audio
Ambience Mode: flutter_soloud
```

Flutter’s official audio cookbook documents `flutter_soloud` for playing or streaming sound and music, including background music. [web:323][web:324]

## Sound requirements

Every Ambience sound must be:

- Seamless or naturally loopable
- Free of voices, advertisements, music, or recognizable copyrighted content
- Suitable for low-volume background playback
- Free of harsh high frequencies
- Long enough to loop naturally, ideally 30 seconds or more
- Licensed for redistribution inside an app

Avoid one-shot effects as main layers. A thunderclap can be an occasional accent, but rain, wind, fire, ocean, and noise layers must loop smoothly.

## Initial sound pack

Download **one candidate for each sound below**. Do not add 20 sounds immediately; start with a small, high-quality pack.

| Sound | Type | Use |
|---|---|---|
| Rain | Continuous loop | Main relaxation/sleep layer |
| Distant thunder | Occasional accent | Adds atmosphere to rain |
| Campfire | Continuous loop | Cozy/fire preset |
| Ocean waves | Continuous loop | Calm/relaxation preset |
| Birds | Continuous ambient layer | Nature preset |
| White noise | Continuous loop | Focus/sleep layer |

### Priority download order

1. Rain loop
2. Ocean waves loop
3. Campfire loop
4. Distant thunder
5. Birds ambience
6. White noise loop

## Sound source: Pixabay

Use **Pixabay** as the primary source for the first Ambience Mode sound pack.

Pixabay provides royalty-free sound-effect searches and MP3 downloads. Its listings indicate no attribution is required, but the user should still save the individual sound page URL, author name, license details, and download date for each file.

### Direct search links

| Sound | Pixabay search |
|---|---|
| Rain | https://pixabay.com/sound-effects/search/rain%20sounds%20loop/ |
| Loopable rain | https://pixabay.com/sound-effects/search/loopable%20rain/ |
| Rain ambience | https://pixabay.com/sound-effects/search/rain%20ambient/ |
| Thunder | https://pixabay.com/sound-effects/search/thunder/ |
| Campfire | https://pixabay.com/sound-effects/search/campfire%20/ |
| Ocean waves | https://pixabay.com/sound-effects/search/ocean%20loop/ |
| Ocean waves alternative | https://pixabay.com/sound-effects/search/ocean%20waves%20sound/ |
| Birds / nature | https://pixabay.com/sound-effects/search/ocean%20birds%20waves/ |
| White noise / seamless loops | https://pixabay.com/sound-effects/search/seamless%20loop/ |
| Fire loops | https://pixabay.com/sound-effects/search/looped%20fire%20sound/ |

Pixabay has large royalty-free result sets for looping rain, ocean loops, campfire sounds, and looped fire sounds. [web:347][web:349][web:361][web:362][web:366]

### What to search for

Use these terms when searching:

```text
rain loop
loopable rain
rain ambience
distant thunder
thunderstorm ambience
campfire loop
fireplace loop
ocean waves loop
sea loop
birds ambience
nature ambience
white noise loop
brown noise loop
fan loop
```

### What to avoid

Avoid files described as:

```text
one shot
short effect
SFX hit
voice
music
cinematic
movie trailer
horror
close lightning strike
```

For thunder, choose **distant thunder**, **low rumble**, or **thunderstorm ambience**, not a close lightning crack.

## Download checklist

For each sound:

1. Open the Pixabay sound page.
2. Play the entire sound.
3. Listen for a clean loop with no click, gap, or sudden change.
4. Confirm there are no voices, ads, music, or recognizable copyrighted content.
5. Save the sound page URL.
6. Save the author name and license information.
7. Save the download date.
8. Download the MP3.
9. Test it by looping it manually for 2–3 minutes.
10. Only add it to RemoteTunes if it passes the loop test.

## License tracking

Create a file called:

```text
ambience_sound_licenses.csv
```

Use these columns:

```csv
sound_id,sound_name,source_url,author,license,download_date,file_name,notes
```

Example:

```csv
rain-01,Rain,Pixabay sound page URL,Author Name,Pixabay Content License,2026-11-25,rain-loop-01.mp3,Good seamless loop
thunder-01,Distant Thunder,Pixabay sound page URL,Author Name,Pixabay Content License,2026-11-25,thunder-distant-01.mp3,Use at low volume
```

Never distribute a sound unless its license permits redistribution inside an app.

## Asset naming

Save downloads using this naming convention:

```text
rain-loop-01.mp3
rain-loop-02.mp3
thunder-distant-01.mp3
campfire-loop-01.mp3
ocean-waves-loop-01.mp3
birds-ambient-01.mp3
white-noise-loop-01.mp3
```

Use `-01`, `-02`, `-03` for alternatives so multiple versions can be tested.

## Asset folder structure

Place selected sounds here:

```text
assets/ambience/
  rain-loop-01.mp3
  thunder-distant-01.mp3
  campfire-loop-01.mp3
  ocean-waves-loop-01.mp3
  birds-ambient-01.mp3
  white-noise-loop-01.mp3
```

Keep original downloaded files outside the app bundle if they are large or unused.

## File format

For Android, test both:

```text
OGG Vorbis
AAC / M4A
```

Keep the original MP3 or WAV only as a source file if needed. For the app bundle, use an efficient compressed format and keep each loop short.

Recommended target:

```text
30–90 seconds per seamless loop
```

## Ambience layer model

```dart
class AmbienceLayer {
  final String id;
  final String name;
  final String assetPath;
  final double volume;
  final bool isPlaying;
}
```

Example:

```dart
AmbienceLayer(
  id: 'rain',
  name: 'Rain',
  assetPath: 'assets/ambience/rain-loop-01.mp3',
  volume: 0.6,
  isPlaying: true,
)
```

## Presets

Start with these presets:

| Preset | Layers | Default volumes |
|---|---|---|
| Rainy Night | Rain, Distant Thunder | Rain 60%, Thunder 25% |
| Campfire | Campfire, Wind or Rain | Campfire 70%, Wind 30% |
| Ocean Calm | Ocean Waves, Birds | Waves 70%, Birds 20% |
| Forest Morning | Birds, Wind or Stream | Birds 50%, Wind 30% |
| Study Focus | White Noise, Light Rain | White Noise 50%, Rain 30% |
| Sleep | White Noise, Rain | White Noise 45%, Rain 35% |

Presets should be editable later. For v1, they can be fixed.

## Sleep timer

The sleep timer must fade out gradually. Do not stop all sounds abruptly.

```text
Timer set: 45 minutes

At 40 minutes: begin slow fade
At 45 minutes: stop all Ambience layers
```

Offer these timer options:

```text
15 minutes
30 minutes
45 minutes
1 hour
2 hours
No timer
```

## Background playback

Ambience must continue when the user locks the phone or switches apps.

Use the appropriate Android foreground-service/background-audio setup for the Ambience engine.

The Player should show a persistent Android notification:

```text
RemoteTunes Ambience
Rainy Night — 42 minutes remaining
[ Pause ] [ Stop ]
```

`just_audio_background` is an add-on for `just_audio` that supports background playback and media notifications, but evaluate the correct background solution for the chosen Ambience engine. [web:327]

## Controller commands

Add these commands to the existing protocol.

### Start preset

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startAmbience",
    "presetId": "rainy-night"
  }
}
```

### Change layer volume

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "setAmbienceLayerVolume",
    "layerId": "rain",
    "volume": 0.6
  }
}
```

### Stop Ambience

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "stopAmbience"
  }
}
```

### Set sleep timer

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "setAmbienceTimer",
    "minutes": 45
  }
}
```

## Controller UI

```text
Ambience Mode

Preset:
[ Rainy Night ] [ Campfire ] [ Ocean Calm ]

Rain            [=========---] 60%
Thunder         [==----------] 25%
Campfire        [------------] 0%
Birds           [------------] 0%
White Noise     [------------] 0%

Timer:
[ Off ] [ 15m ] [ 30m ] [ 45m ] [ 1h ]

[ Start Ambience ] [ Stop ]
```

## Build phases

### 9.1 — Minimum Ambience Mode

Build only this:

- 6 selected ambient sounds
- 3 presets
- Start/stop Ambience
- Individual volume sliders
- Sleep timer
- Background playback
- Controller can start/stop/change volumes

### 9.2 — Better Ambience

Add:

- More sounds
- More presets
- Save custom mixes
- Recently used mixes
- Fade-in when starting
- Fade-out when timer ends

### 9.3 — Sound packs

Add:

- Downloadable sound packs
- Offline sound storage
- Optional free/premium sound categories

## Legal rule

Do **not** copy sounds from Ambience, Calm, BetterSleep, YouTube, Spotify, TikTok, Instagram, or other sleep-sound apps.

Use only:

- Sounds recorded by the user
- Sounds licensed for app redistribution
- Creative Commons sounds with terms permitting redistribution and commercial use
- Public-domain sounds
- Pixabay sounds whose current license permits the intended use

Ambience is described as a mixer of relaxing nature, ASMR, and music sounds, but its sound files are not automatically free for reuse in another app. [web:326]

## Success criteria

Ambience Mode is successful when:

- User can start a preset from the Controller.
- Player plays multiple ambient layers simultaneously.
- User can adjust each layer volume independently.
- Sounds loop without noticeable gaps.
- Sleep timer fades out and stops playback.
- Ambience continues in the background.
- Existing music playback, queue, and remote control remain unaffected.
- All included sounds have documented licenses and sources.

## Implementation notes for coding agent

- Build Ambience Mode as a separate Player feature.
- Use `flutter_soloud` for multiple simultaneous ambient layers.
- Keep `just_audio` for normal music playback.
- Do not add Ambience sounds to the music queue.
- Start with six sounds and three presets.
- Require seamless looping.
- Add individual volume controls.
- Add a sleep timer with gradual fade-out.
- Support background playback.
- Add Controller commands for start, volume, timer, and stop.
- Track every sound’s source, author, license, and download date.
- Do not copy sounds from other sleep apps or streaming platforms.
