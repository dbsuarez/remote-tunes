# RemoteTunes Multi-Stage Journey Curve — Handoff Spec

## Purpose

Add a **Journey** mode to Ambience Mode for Binaural Beats, Solfeggio Tones, and Isochronic Tones. Instead of a flat looping tone, the session follows a multi-stage curve that builds, peaks, and releases over time, creating anticipation and a more immersive experience.

## Core idea: ADSR for sessions

The classic ADSR envelope (Attack, Decay, Sustain, Release) is how sound designers shape how a tone evolves over time. We adapt this same logic to a full session, where instead of shaping a single note, we shape the entire 20-30 minute journey.

| ADSR stage | Session equivalent | What it does |
|---|---|---|
| Attack | Settle/Warm-up | Ease the listener in, low intensity |
| Decay | Build | Gradually ramp intensity up |
| Sustain | Peak/Hold | Hold at maximum intensity |
| Release | Wind-down | Ease back down to baseline |

## Multi-stage curve (30 min example)

```text
Time (min)   0    2    10   20   25   30
             |----|----|----|----|----|
Beat (Hz)    4    4 →  10   10   10 → 4
Volume       0.2  0.2→ 0.5  0.5  0.5→ 0.2
Ambient      off  fade→ on   on   fade→ off
             in        in         out
```

### Stage 1: Settle (0-2 min)
- Beat: 4 Hz (theta, calm)
- Volume: 0.2 (low)
- Ambient: fades in from off
- Purpose: ease the listener in, establish a baseline

### Stage 2: Build (2-10 min)
- Beat: ramps 4 → 10 Hz (theta → alpha)
- Volume: ramps 0.2 → 0.5
- Ambient: fully in
- Purpose: gradually increase intensity, build anticipation

### Stage 3: Peak (10-20 min)
- Beat: holds at 10 Hz (alpha)
- Volume: holds at 0.5
- Ambient: fully in
- Purpose: sustain at maximum intensity

### Stage 4: Release (20-25 min)
- Beat: ramps 10 → 4 Hz (alpha → theta)
- Volume: ramps 0.5 → 0.2
- Ambient: starts fading out
- Purpose: ease back down

### Stage 5: Fade Out (25-30 min)
- Beat: holds at 4 Hz
- Volume: ramps 0.2 → 0
- Ambient: fully out
- Purpose: return to baseline, end cleanly

## How to implement the curve

Keep the carrier steady (e.g. 200 Hz) and only ramp the beat frequency and volume. This is the standard approach for dynamic binaural sessions. The offset (right ear) frequency changes while the base (left ear) stays fixed, creating a smooth ramp.

```dart
// Pseudocode for the multi-stage curve
double beatAt(double t) {
  if (t < 2) return 4;
  if (t < 10) return lerp(4, 10, (t - 2) / 8);
  if (t < 20) return 10;
  if (t < 25) return lerp(10, 4, (t - 20) / 5);
  return 4;
}

double volumeAt(double t) {
  if (t < 2) return lerp(0, 0.2, t / 2);
  if (t < 10) return lerp(0.2, 0.5, (t - 2) / 8);
  if (t < 20) return 0.5;
  if (t < 25) return lerp(0.5, 0.2, (t - 20) / 5);
  return lerp(0.2, 0, (t - 25) / 5);
}
```

For isochronic tones, the same curve applies but to the pulse rate instead of the beat frequency. For Solfeggio tones, only the volume ramps (the frequency stays fixed since it's a single tone).

## Ambient layer sync

The ambient layer (rain, ocean, wind) should fade in and out on its own timeline, slightly offset from the tone so they don't peak at the exact same moment. This creates a richer, more layered experience.

```text
Tone volume:    0.2 → 0.5 → 0.5 → 0.2 → 0
Ambient volume: 0 → 0.3 → 0.3 → 0.3 → 0
                (fades in slightly after tone, fades out slightly before)
```

## Preset journeys

| Journey | Duration | Beat arc | Ambient |
|---|---|---|---|
| Build | 30 min | 4 → 10 → 4 Hz | Rain fades in/out |
| Deep Dive | 45 min | 2 → 8 → 2 Hz | Ocean fades in/out |
| Quick Spark | 15 min | 6 → 12 → 6 Hz | None |
| Wind Down | 20 min | 10 → 4 → 2 Hz | Soft wind |

## UI Controls for Preset Journeys

### Journey picker (main screen)

```text
Journeys

[ Build ]  [ Deep Dive ]  [ Quick Spark ]  [ Wind Down ]

Build
30 min · 4 → 10 → 4 Hz · Rain
[ Play ]
```

Each journey is a card with the name, duration, beat arc, and ambient layer. Tapping a card opens the detail view.

### Journey detail (before play)

```text
Build — 30 min

Beat arc:  4 → 10 → 4 Hz
Volume:    0.2 → 0.5 → 0.2
Ambient:   Rain, fades in/out

[ Settle ] [ Build ] [ Peak ] [ Release ] [ Fade Out ]
     ●────────●────────●─────────●─────────●

[ Play Journey ]
```

The stepper shows the 5 phases with the current position marked. This gives the user a clear picture of the arc before they start.

### Journey playing (Now Playing)

```text
Build — 30 min
Currently: Build (2-10 min)

[ Settle ] [ Build ] [ Peak ] [ Release ] [ Fade Out ]
     ●────────●────────●─────────●─────────●
              ▲ you are here

Beat: 7 Hz (ramping)
Volume: 0.35 (ramping)
Ambient: Rain (fully in)

[ Pause ]  [ Stop ]
```

The stepper highlights the current phase, and the beat/volume values update live as the session progresses. This reinforces the arc visually as well as audibly.

### Phase detail (tap a phase)

```text
Build (2-10 min)

Beat: ramps 4 → 10 Hz
Volume: ramps 0.2 → 0.5
Ambient: Rain fades in

Purpose: gradually increase intensity, build anticipation
```

Tapping any phase in the stepper shows its details (what changes, over what time range, and why). This gives the user context without cluttering the main view.

### Custom journey builder

```text
Custom Journey

Name: [ My Journey        ]
Duration: [====----] 30 min

[ Settle ] [ Build ] [ Peak ] [ Release ] [ Fade Out ]
     ●────────●────────●─────────●─────────●

Tap a phase to edit:
  Beat start: [====----] 4 Hz
  Beat end:   [======--] 10 Hz
  Volume start: [==------] 0.2
  Volume end:   [=====---] 0.5
  Ambient: [ Rain ▼ ]  Fade in/out: [✓]

[ Save Journey ]  [ Preview ]
```

The user can tap any phase to edit its start/end values for beat, volume, and ambient. This gives full flexibility while keeping the UI simple.

### UI components needed

| Component | Purpose | Flutter package |
|---|---|---|
| Horizontal stepper | Show the 5 phases | `easy_stepper` or `step_progress` |
| Progress indicator | Show current position in the journey | `step_progress_indicator` |
| Sliders | Edit beat/volume/ambient values | Built-in `Slider` |
| Dropdown | Pick ambient layer | Built-in `DropdownButton` |
| Cards | Journey picker | Built-in `Card` |

### UI build steps

- [ ] Build the journey picker (card list of 4 presets)
- [ ] Build the journey detail view (stepper + beat/volume/ambient summary)
- [ ] Build the Now Playing journey view (live stepper + live values)
- [ ] Build the phase detail view (tap a phase for details)
- [ ] Build the custom journey builder (editable stepper + sliders)
- [ ] Wire up Controller commands (`startJourney`, `stopJourney`, `pauseJourney`)
- [ ] Test the stepper updates live as the session progresses
- [ ] Test the custom builder saves and loads correctly

### UI success criteria

- User can see the full arc (5 phases) at a glance.
- Current phase is clearly highlighted during playback.
- Beat/volume/ambient values update live.
- User can tap a phase for details.
- User can build and save a custom journey.
- UI is clean and not overwhelming on mobile.

## Controller commands

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "startJourney",
    "journey": "build",
    "duration": 30
  }
}
```

Also add `stopJourney` and `pauseJourney`. The journey should work as one more Ambience layer, so it can mix quietly under music or ambient sounds and use the same sleep timer.

## Build steps

- [ ] Define a session as a timeline of 5 stages with target beat/frequency, volume, and ambient level at each stage boundary
- [ ] Implement interpolation (linear or smoothstep) between stage boundaries
- [ ] Keep carrier steady, ramp only beat and volume
- [ ] Sync ambient layer on its own slightly offset timeline
- [ ] Add a UI showing the current phase and progress
- [ ] Add 4 preset journeys (Build, Deep Dive, Quick Spark, Wind Down)
- [ ] Add Controller commands: `startJourney`, `stopJourney`, `pauseJourney`
- [ ] Test that transitions are smooth (no clicks or jumps)
- [ ] Test battery/CPU over 30+ minutes of real-time generation

## Success criteria

- Clear audible arc (build, peak, release) that the listener can feel.
- Smooth transitions, no clicks or jumps between stages.
- Ambient layer fades in/out in sync but slightly offset from the tone.
- Works for 30+ minute sessions without CPU/battery issues.
- User can also build a custom journey with their own stages and timings.
- No medical or spiritual claims in the UI.
