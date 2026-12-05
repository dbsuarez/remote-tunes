# RemoteTunes MIDI/Karaoke Player — Handoff Spec

## Purpose

Add a MIDI/Karaoke player to RemoteTunes so users can play `.mid` and `.kar` files (with embedded lyrics) and sing along. This is a new feature category alongside the existing music library and Ambience Mode.

## What the user has

The user has a bunch of `.kar` and `.mid` files they already use in MidiClef for singing. These files have lyrics embedded inside them (as MIDI meta events), so no separate `.lrc` files are needed.

## What a KAR/MIDI file with lyrics is

| File type | Where lyrics live | How they're timed |
|---|---|---|
| `.kar` (Karaoke MIDI) | Text meta events (type 0x01), one syllable per event | Each syllable has its own timestamp |
| `.mid` with lyrics | Lyric meta events (type 0x05) | Each syllable/word has its own timestamp |

In a `.kar` file, lyrics are broken into syllables and stored as text events at the exact time each syllable should be sung. In a regular `.mid` file with lyrics, they're stored as Lyric meta events (type 0x05) with timestamps.

## How it works

```text
MIDI/KAR file (.mid/.kar) → parse → extract lyrics + music → play via soundfont → display lyrics synced
```

The same file contains both the music (notes, instruments) and the lyrics (timed text events). Parse it once, get both, play the music through a soundfont, and display the lyrics in sync.

## Packages to use

| Package | What it does |
|---|---|
| `flutter_midi_pro` | MIDI playback through a soundfont (`.sf2`), with tempo control, seek, loop |
| `flutter_lyric` | Karaoke lyrics display with word-timed highlighting and smooth scrolling |
| `audioplayers` or `record` | Voice recording over the MIDI (optional, Phase D) |

## Feature list

| Feature | What it does | Phase |
|---|---|---|
| MIDI playback | Plays `.mid`/`.kar` files through a soundfont | A |
| Embedded lyrics | Extracts lyrics from inside the MIDI/KAR file | A |
| Karaoke display | Shows lyrics synced to playback | B |
| Tempo control | Speed up/slow down for practice | C |
| Key change | Transpose the MIDI for vocal range | C |
| Voice recording | Record your singing over the MIDI | D (optional) |

## Orientation: portrait app, landscape karaoke

Keep the whole app locked to portrait by default, and only unlock landscape on the Karaoke Now Playing screen. When the user leaves that screen, snap back to portrait.

```dart
// In main.dart — lock whole app to portrait
SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

// In KaraokeScreen — allow landscape
@override
void initState() {
  super.initState();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
}

@override
void dispose() {
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  super.dispose();
}
```

## Karaoke screen layout (landscape)

```text
┌─────────────────────────────────────────────────────────┐
│  [Song Title]                    [Artist]               │
│                                                         │
│  ┌───────────────────────────────────────────────────┐  │
│  │                                                   │  │
│  │   Previous lyric line (dimmed)                    │  │
│  │                                                   │  │
│  │   CURRENT LYRIC LINE (big, highlighted)           │  │
│  │                                                   │  │
│  │   Next lyric line (dimmed)                        │  │
│  │                                                   │  │
│  └───────────────────────────────────────────────────┘  │
│                                                         │
│  [◀◀]  [▶▶]  [⏸]  [⏹]     Tempo: [====]  Key: [-2]     │
│                                                         │
│  [ Record ]  [ Stop Rec ]  [ Play Rec ]                 │
└─────────────────────────────────────────────────────────┘
```

Big lyrics are the main focus, controls along the bottom edge so they don't distract.

## Lyrics display rules

| Element | Behavior |
|---|---|
| Current line | Large, highlighted, centered |
| Previous line | Smaller, dimmed, above |
| Next line | Smaller, dimmed, below |
| Word highlighting | Current word highlighted as it's sung (if the file has word-level timing) |
| Auto-scroll | Lyrics scroll smoothly to keep the current line centered |

## Controls

| Control | Placement | Behavior |
|---|---|---|
| Play/Pause | Bottom center | Toggles playback |
| Seek back/forward | Bottom left/right of play | Skip 5-10 seconds |
| Tempo slider | Bottom right | 0.5x to 2x speed |
| Key change | Bottom right | -6 to +6 semitones |
| Record | Bottom left | Starts/stops mic recording |
| Play recording | Bottom left | Plays back your recording |

## Portrait fallback

If the user rotates back to portrait mid-song, show a simplified version:

```text
┌─────────────────┐
│  [Song Title]   │
│                 │
│  Current lyric  │
│  line (medium)  │
│                 │
│  Next lyric     │
│                 │
│  [⏸] [⏹]        │
│  Tempo [====]   │
│  Key [-2]       │
└─────────────────┘
```

Use `OrientationBuilder` to switch between the two layouts.

## How it fits RemoteTunes

- Karaoke is a new route/screen that unlocks landscape; the rest of the app stays portrait.
- The Player handles MIDI playback and lyric extraction.
- The Controller handles playback control from a second phone.
- Works alongside the existing music library and Ambience Mode.

## Controller commands

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "playMidi",
    "filePath": "/path/to/song.mid"
  }
}
```

Also add `pauseMidi`, `stopMidi`, `seekMidi`, `setTempo`, `setKey`, `startRecording`, `stopRecording`, `playRecording`.

## Build steps

- [ ] Add `flutter_midi_pro` package
- [ ] Bundle or let user load a soundfont (`.sf2`)
- [ ] Add MIDI/KAR file picker and library
- [ ] Write a parser to extract lyric/text meta events with timestamps
- [ ] Feed extracted lyrics to `flutter_lyric` for display
- [ ] Implement play/pause/seek/stop
- [ ] Lock whole app to portrait in `main.dart`
- [ ] Create KaraokeScreen with landscape orientation in `initState`
- [ ] Restore portrait in `dispose`
- [ ] Build landscape layout (big lyrics, controls along bottom)
- [ ] Build portrait fallback layout (smaller lyrics, fewer controls)
- [ ] Use `OrientationBuilder` to switch layouts
- [ ] Add tempo control slider
- [ ] Add key change (transpose) slider
- [ ] Add record/play recording buttons (Phase D, optional)
- [ ] Add Controller commands (`playMidi`, `pauseMidi`, `seekMidi`, `setTempo`, `setKey`)
- [ ] Test on both Infinix phones (portrait and landscape)
- [ ] Test with a few of the user's actual `.kar` and `.mid` files

## Success criteria

- MIDI/KAR files play correctly through a soundfont.
- Lyrics extracted from inside the file display correctly, synced to playback.
- Tempo and key change work.
- Karaoke screen rotates to landscape automatically; rest of app stays portrait.
- Portrait fallback works if user rotates back.
- Controller can control playback from a second phone.
- Works alongside the existing music library and Ambience Mode.
- No medical or spiritual claims in the UI.

## Recommended build order

1. Phase A: MIDI playback with a soundfont, basic play/pause/seek
2. Phase B: Karaoke lyrics display synced to the MIDI
3. Phase C: Tempo control and key change
4. Phase D: Voice recording over the MIDI (optional)
