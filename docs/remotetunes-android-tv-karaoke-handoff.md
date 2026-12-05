# RemoteTunes Android TV Karaoke Display — Handoff Spec

## Purpose

Add a lightweight RemoteTunes app (or TV mode) for Android TV that receives song info, lyrics, and playback commands from the phone running RemoteTunes. The TV displays large karaoke lyrics locally, avoiding the choppy screen-casting problem.

## Why this approach

Screen casting the phone to the TV is choppy because it sends the entire phone display plus audio continuously. Instead, the phone sends only small data (song info, lyrics, commands), and the TV renders the big lyrics locally.

```text
Phone RemoteTunes → local Wi‑Fi → TV RemoteTunes app → TV screen + TV speakers
       │
       └── sends: play/pause, tempo, key, current lyric line, song info
```

The phone remains the controller; the TV becomes the display and speaker. This is an extension of the existing Controller architecture, but instead of controlling another phone, it controls a TV app.

## What gets sent

| Data | Size | Why |
|---|---:|---|
| Song title / artist | Tiny | Display on TV |
| Play / pause / seek / stop | Tiny | Control playback |
| Tempo and key changes | Tiny | Adjust the MIDI |
| Current lyric line / word timing | Tiny | Update karaoke lyrics |
| Audio stream | Larger | TV plays the sound |

For lyrics, the phone sends the current lyric event just before it is due, rather than streaming video. This is a tiny amount of data and should stay smooth.

## Audio flow (primary mode)

```text
Phone loads .mid/.kar → parses lyrics → generates MIDI audio via soundfont
→ streams audio to TV over local Wi‑Fi (raw TCP/PCM or WebSocket)
→ TV receives stream → plays through TV speakers
→ TV also displays lyrics synced to the stream
```

The phone remains the "brain": it handles the MIDI file, soundfont, lyrics, tempo, and key changes. The TV is the "speaker and big screen."

- The phone generates the MIDI audio through the soundfont.
- The phone streams that audio to the TV over local Wi‑Fi.
- The TV receives and plays that stream through its speakers.
- Use raw TCP with PCM for low latency, or WebSocket as an alternative.
- The TV does NOT need the MIDI engine or soundfont.
- The TV app only needs to: receive the audio stream, receive lyric timing, display lyrics, and play the audio.

## Latency consideration

Since the phone generates the audio and streams it, there will be a small delay between the phone's playback clock and what the TV speaker outputs. For karaoke, this is usually fine if the delay is small (under ~200 ms).

The coder can compensate by:
- Sending a "start time" timestamp with the audio stream.
- Having the TV delay lyric display by the same amount.
- Using a small buffer on the TV to smooth out network jitter.

## Two ways to handle audio

| Approach | What happens | Best for |
|---|---|---|
| Phone plays audio; TV shows lyrics | Phone sends only lyrics/commands; TV is silent or low-volume | Simplest fallback |
| TV plays audio (primary) | Phone streams audio; TV plays through speakers | Big TV sound, karaoke |

For karaoke, **TV plays the audio** is the primary mode: the phone streams the audio, and the TV outputs it through its speakers. This avoids screen casting entirely.

## TV app layout

Android TV apps should use landscape layouts, generous spacing, and scalable text sizes. The karaoke screen is already landscape-oriented, so it maps well.

```text
┌──────────────────────────────────────────────────────────┐
│                    SONG TITLE — ARTIST                    │
│                                                          │
│           Previous lyric line (dimmed)                   │
│                                                          │
│        CURRENT LYRIC LINE — VERY LARGE                   │
│                                                          │
│           Next lyric line (dimmed)                       │
│                                                          │
│              Connected: [Phone Name]                     │
└──────────────────────────────────────────────────────────┘
```

The TV app needs almost no controls: the phone does the controlling. Android TV layouts are designed for large screens and remote-friendly navigation.

## Connection method

Use a local WebSocket between the phone and TV app:

- Phone discovers the TV on the home Wi‑Fi.
- User confirms/pairs once.
- Phone sends JSON commands and lyric updates.
- TV app renders lyrics and responds to commands.

WebSockets support two-way real-time communication and are a common approach for phone-to-TV app communication. Both devices must be on the same local network, and Android 13+ may require local-network permissions.

For the audio stream itself, prefer a raw TCP socket with PCM chunks for lowest latency; WebSocket is an acceptable alternative.

## What changes in RemoteTunes

| Component | Phone app | TV app |
|---|---|---|
| Music/MIDI library | Full library and file picker | Receives selected song |
| MIDI playback | Generates/plays audio, streams to TV | Receives audio stream, plays it |
| Lyrics extraction | Parses KAR/MIDI lyrics | Receives timed lyrics |
| Karaoke display | Small/phone-sized | Huge TV-friendly lyrics |
| Controls | Full controls | Minimal or none |
| Controller | Can still control the phone | Receives commands from phone |

This keeps the existing phone app intact and adds a TV display mode rather than replacing it.

## Build plan

| Phase | What to build |
|---|---|
| A | Basic TV app: connects to phone, shows song title and lyrics |
| B | Phone sends timed lyric events; TV displays them in sync |
| C | Phone streams audio; TV plays it through speakers |
| D | Phone sends playback commands; TV shows status |
| E | Polish: pairing screen, connection status, auto-reconnect, TV remote navigation |

Start with A, B, and C — they solve the choppy-screen-cast problem and give full karaoke output.

## Build steps

- [ ] Create a separate Flutter TV app (or TV mode inside RemoteTunes)
- [ ] Add Android TV manifest support (Leanback launcher, TV banner)
- [ ] Build a landscape TV layout with huge lyrics
- [ ] Add local WebSocket server on the phone or TV
- [ ] Add device discovery/pairing between phone and TV
- [ ] Send song title, artist, and lyric events from phone to TV
- [ ] Sync lyrics to the phone’s MIDI playback clock
- [ ] Implement audio streaming from phone to TV (raw TCP/PCM preferred)
- [ ] TV app receives audio stream and plays through speakers
- [ ] Add play/pause/seek/tempo/key commands from phone to TV
- [ ] Test on the actual Android TV
- [ ] Test with real .kar and .mid files

## Success criteria

- TV app connects to the phone over local Wi‑Fi.
- Lyrics appear on the TV in sync with the phone’s playback.
- Audio streams from the phone and plays through the TV speakers.
- No screen casting is required.
- Playback is smooth, with no choppiness.
- Phone remains the controller.
- Works with existing .kar and .mid files.
- TV layout is readable from across the room.

This is a much better architecture than screen casting: the phone sends small control/lyric data plus the audio stream, and the TV renders the big display and plays the sound locally.
