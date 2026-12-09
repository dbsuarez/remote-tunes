# Karaoke: what LetSingOke and SongHub have that RemoteTunes does not

Written 2026-12-09 from the two public READMEs only. Neither repository has a licence or source code (only a README,
a manifest and APKs), so this is a list of **ideas**. Everything is to be built our own way; no code is copied and no
APK is taken apart.

## What we already have (no gap)

.kar/.mid with word-by-word lit lyrics, soundfonts (GeneralUser GS bundled, FluidR3, MuseScore, own .sf2/.sf3),
speed and key, volume, playlists (shuffle, reorder), previous/next, full-screen lyrics with a moving, picture or video
background and fit/move, two-line karaoke layout, title card at the start, TV mode (a phone or an Android TV as the
screen, with the sound made on the TV), YouTube screen (Tube-oke) with own lists, tag editing of .kar/.mid.

## Gaps, ranked by value for a home karaoke night

| # | Idea | Seen in | Why it matters | Size |
|---|------|---------|----------------|------|
| 1 | **Song queue / reserve with singer names** (add songs while one plays, "next up" badge on screen) | LSO, SongHub | The core of a party. We have playlists but no live queue to add to. | M |
| 2 | **Fair turns** (queue rotates between singers) | LSO (YouTube Oke) | Small add-on once #1 exists. | S |
| 3 | **Phone as remote for the TV: search and reserve from a phone** | LSO Web Remote, SongHub Smart Link | We have TV link for the player; a "song book" page the guests open in a browser (we already have a phone web server) is natural. | M |
| 4 | **Melody voice / guide track** (mute or lower the singer's melody channel, or play it with a chosen instrument) | LSO | Lets a beginner learn the tune; our MIDI reader already splits channels. | M |
| 5 | **Lyric timing nudge** (± seconds, live) | LSO, SongHub | Many .kar files are slightly off; cheap fix. | S |
| 6 | **Tempo/key reset and "remember per song"** | LSO | We have speed and key; remembering per song is the gap. | S |
| 7 | **Lyric look settings**: font size, colours, outline/shadow, position | both | We have layout choices but little font/colour control. | M |
| 8 | **Singer 1 / Singer 2 colours for duets** (read from the .kar markers) | LSO | Pretty and cheap if the file has the markers. | S |
| 9 | **Microphone pass-through with echo/reverb** and input choice | LSO | Needs low latency audio; risky on Android. Try only after #1-#5. | L |
| 10 | **Pitch guide + scoring** (Easy/Medium/Hard, applause and "score line" messages) | LSO | The "game" part. Large: pitch detection from the mic against the MIDI melody. | L |
| 11 | **Background folders**: a folder of videos/photos used as a slideshow, with categories | SongHub, LSO | We pick one picture or video; rotating through a folder is easy. | S |
| 12 | **Camera as background** | both | Fun; permission and preview only. | S |
| 13 | **Countdown pictures** (3-2-1) before a song | both | Small polish; the title card already exists. | S |
| 14 | **Plain MP3 + lyrics file (.lrc)** songs, not only MIDI | SongHub (mp3 songs) | Our music player already has synced lyrics; a "karaoke" view for recorded songs mostly exists. | S |
| 15 | **Record yourself singing** (camera + backing + lyrics) | LSO | Large; later. | L |
| 16 | **Song codes / numeric search** (type 4 digits to reserve) | LSO | Nice with a TV remote; low priority on phones. | S |
| 17 | **Rankings / recently added / favourites** in the karaoke list | LSO | We have play counts elsewhere; reuse. | S |
| 18 | **Lite mode** | both | Not needed: our karaoke is already light. | - |

Not worth copying: games and arcade, movies, IPTV, anime, number-key sounds, the loudness booster for web streams.
They are other apps, not karaoke.

## Our own known problems, to fix before adding the fun

- Karaoke pause restarts the song (on the owner's later list).
- Lyrics screen should keep the screen on.
- TV mode: picture cropping, and the link drops when the phone locks.

## Suggested order

1. **Live queue with singer names + fair turns** (#1, #2) — the biggest step toward a party.
2. **Lyric timing nudge + remember key/speed per song** (#5, #6) — small, makes bad files usable.
3. **Phone song book through the web server** (#3) — guests reserve songs from their own phones.
4. **Melody guide track** (#4), then **duet colours** (#8) and **lyric look** (#7).
5. **Mic + scoring** (#9, #10) only after those, as a separate project, because it needs a design of its own.
