# RemoteTunes SBG Reader — Handoff Spec

## Purpose

Add support for importing `.sbg` (SBaGen Binaural Beat) files into RemoteTunes, letting users import pre-made binaural beat sessions and play them as journeys.

An `.sbg` file is a text-based session file created by the SBaGen program. It describes a sequence of binaural beat segments — carrier frequency, beat frequency, and timing — which SBaGen then renders into audio.

## What an SBG file is

```text
# Example SBG session structure
-seq1: 200/4, 200/10, 200/4
```

This says: play 200 Hz carrier with 4 Hz beat, then 10 Hz beat, then back to 4 Hz — essentially a multi-stage journey, which maps directly to the journey curve already built in RemoteTunes.

## How it fits RemoteTunes

The journey mode already has the exact same concept: a timeline of stages with changing beat/frequency and volume. An SBG reader lets users import a pre-made session file and have RemoteTunes play it as a journey.

```text
SBG file → parse stages → map to journey timeline → play via soloud
```

## How to build it

| Step | What to do |
|---|---|
| 1 | Parse the `.sbg` file (it's text-based, so a simple parser works) |
| 2 | Extract the sequence of segments (carrier, beat, duration) |
| 3 | Map each segment to a journey stage (Settle, Build, Peak, etc.) |
| 4 | Feed the parsed timeline into the existing journey curve logic |
| 5 | Play via `flutter_soloud` real-time generation |

Since SBG files are plain text, parsing them is straightforward. The main work is mapping the SBG segment structure to the journey stage structure, which is a close conceptual match.

## UI for SBG import

```text
Journeys

[ Build ] [ Deep Dive ] [ Quick Spark ] [ Wind Down ] [ Import SBG ]

Import SBG
[ Choose File ]
File: mysession.sbg
Stages found: 3
Duration: 30 min

[ Preview ]  [ Play ]
```

The user picks an `.sbg` file, RemoteTunes parses it and shows a summary (stages, duration), then plays it as a journey.

## Pros and cons

| Pros | Cons |
|---|---|
| Lets users import existing sessions | Adds a file parser (more code) |
| Reuses the journey curve logic | SBG format may have quirks to handle |
| No need to build sessions from scratch | Limited to binaural beats (not Solfeggio/isochronic) |
| Text-based, easy to parse | Need to handle malformed files gracefully |

## Controller command

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "importSBG",
    "filePath": "/path/to/mysession.sbg"
  }
}
```

Also add `previewSBG` and `playSBG`. The imported journey should work as one more Ambience layer, so it can mix quietly under music or ambient sounds and use the same sleep timer.

## Build steps

- [ ] Write a parser for `.sbg` files (text-based)
- [ ] Extract segments (carrier, beat, duration) from the file
- [ ] Map segments to journey stages (Settle, Build, Peak, etc.)
- [ ] Feed the parsed timeline into the existing journey curve logic
- [ ] Add an "Import SBG" button to the Journeys screen
- [ ] Add a file picker and preview (stages, duration)
- [ ] Add error handling for malformed files
- [ ] Test with a few sample SBG files
- [ ] Test that the imported journey plays correctly via soloud

## Success criteria

- User can import an `.sbg` file and see a preview (stages, duration).
- Imported journey plays correctly via soloud.
- Malformed files are handled gracefully (error message, not crash).
- Works alongside the existing preset journeys and custom builder.
- No medical or spiritual claims in the UI.
