# RemoteTunes Real-Time Vocal Removal — Handoff Spec

## Goal

Add a **Vocals Off** toggle to the music Now Playing screen. When enabled, the Player reduces or removes the vocal track in real time, while the music keeps playing.

This only applies to audio played by RemoteTunes itself (local files or Cloud Library URLs). It will not affect YouTube, Spotify, or any other app playing audio in its own process, since RemoteTunes never receives that audio stream.

## What "real-time" means

| Method | Real-time? | Quality | Effort |
|---|---|---|---|
| Center-channel cancel (L-R) | Yes, near-instant | Poor, kills bass, mono-ish | Low |
| Custom DSP with a small model | Near-real-time (chunked) | Good, some artifacts | High |
| Full Demucs/MDX-Net | No, batch-oriented | Best | Not real-time |

The center-cancel method is real-time because it's just a few lines of math per sample, but it sounds thin and hollow. The good models like Demucs and MDX-Net look ahead at future samples, so they aren't suited to true real-time without chunking, which trades quality for latency. A dedicated commercial SDK like AudioShake claims real-time on-device separation under 50 ms, but that's a paid SDK, not something you'd build yourself.

## Architecture

The path is `flutter_soloud`, which supports custom DSP filters running in-place on the audio thread, with zero ring-buffer latency and dry/wet mixing. That's the hook needed. `just_audio` has no custom effect API, only OS-provided effects like the equalizer.

```text
just_audio / soloud → custom DSP filter → speaker
```

The toggle enables or bypasses the filter, with a smooth crossfade so there's no click.

## Option A: center-cancel as a live filter

Write a small C++ or Rust filter that does `left = left - right`, `right = right - left` per sample. This is trivially real-time. The problem is it also cancels centered bass and drums, and it only works on stereo mixes with centered vocals.

A slightly better version keeps low frequencies (below about 150 Hz) from the original mix so bass survives. This is the "OOPS" trick, and it's the cheapest thing that actually works live.

```text
left_out  = left  - right
right_out = right - left
```

With bass preserve:

```text
lowpass(original) mixed back in below 150 Hz
```

## Option B: chunked AI model (the real answer)

Process the stream in small chunks (64 ms windows are used in some Demucs-based work) with a small model, accepting a small buffer delay. This is "near-real-time": the music keeps playing, and the toggle takes effect within a fraction of a second, but there's a short buffer. Quality is much better than center-cancel, though still not as clean as offline separation. The tradeoff is CPU load, battery, and some boundary artifacts between chunks.

## Recommended plan

| Phase | What to build |
|---|---|
| A | Live center-cancel filter in `flutter_soloud`, with a bass-preserve tweak, as a quick win |
| B | A small streaming model (like a Demucs variant) in a custom filter, accepting a short buffer delay |
| C | Only if A and B aren't good enough, consider a paid SDK like AudioShake |

Start with Phase A to prove the toggle and filter pipeline works, then decide whether Phase B's quality is worth the complexity. Phase A is a day or two of work; Phase B is weeks and needs careful testing on your specific phones.

## UI

```text
Now Playing

[ Album Art ]
Song Title
Artist

[ Prev ] [ Play/Pause ] [ Next ]

Vocals Off: [ Toggle ]
```

When toggled on, apply the filter with a 50-100 ms crossfade so there's no pop. When toggled off, crossfade back to the dry signal.

## Controller command

```json
{
  "type": "command",
  "sessionId": "session-id",
  "requestId": "request-id",
  "payload": {
    "action": "setVocalRemoval",
    "enabled": true
  }
}
```

Also add a `vocalRemovalEnabled` field in the Player state so the Controller reflects the toggle.

## Practical notes

- **Latency:** Even the "instant" center-cancel has a few ms of buffer delay from the audio pipeline itself. That's imperceptible for a toggle.
- **CPU and battery:** Real-time DSP runs hot on phones. `flutter_soloud` itself warns about CPU/GPU stress from per-frame operations.
- **Toggle behavior:** Crossfade between dry and wet over 50-100 ms so the effect doesn't pop in.
- **Scope:** This only works on audio your own Player plays. It won't affect YouTube or Spotify running in their own apps, since RemoteTunes never touches that audio stream.
- **Licensing:** Only process songs you own or have the right to use. This is for personal playback, and you shouldn't redistribute the instrumentals.

## Build steps

- [ ] Add a custom DSP filter hook in `flutter_soloud`
- [ ] Implement center-cancel (L-R) filter
- [ ] Add bass-preserve tweak (lowpass below 150 Hz mixed back in)
- [ ] Add a 50-100 ms crossfade for toggle on/off
- [ ] Add `setVocalRemoval` command and state field
- [ ] Add the toggle to the Now Playing UI
- [ ] Test on stereo music files with centered vocals
- [ ] Test on mono files (should not cancel everything)
- [ ] Test CPU and battery impact on both phones
- [ ] Decide whether Phase B (AI model) is worth it based on Phase A results

## Success criteria

- Toggle applies the effect within a fraction of a second, with no click or pop.
- Music keeps playing smoothly during the toggle.
- Bass and drums are not fully destroyed (Phase A with bass preserve).
- Works on both Infinix phones without excessive CPU or battery drain.
- Does not affect audio from other apps.
