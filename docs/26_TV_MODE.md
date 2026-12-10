# RemoteTunes: TV mode (karaoke on an Android TV)

Written 2026-12-05 from `docs/remotetunes-android-tv-karaoke-handoff.md`. Phases A, B and C of that handoff, as one package.

## The one change from the handoff
The handoff has the phone make the sound and stream PCM to the TV. **We do not do that**, because:
- the phone's karaoke sound is made by FluidSynth inside `flutter_midi_pro`; the app cannot get the audio out of it (only a new synth written in Dart could, and it would be slow);
- a stream needs a buffer, so the words would be late or the sound would stutter on a weak Wi-Fi.

Instead **the TV runs RemoteTunes too** (it is the same Flutter app, in *TV mode*) and has its own synthesizer and soundfont.
The phone sends **the .kar/.mid file itself** (usually under 100 KB, 4 MB at the most) and small commands. The TV makes the sound
and shows the words from its own clock, so they are always together, nothing depends on the Wi-Fi once the song has arrived,
and the quality is the same as on the phone. Tempo and key are just commands. Success criteria of the handoff are all met.

## How it fits what exists (nothing is written twice)
| Need | Reused | New |
|---|---|---|
| The player the phone shows | `KaraokePlayerScreen` / `KaraokeSession` are given a `KaraokeEngine` | `TvKaraokeEngine` (a `KaraokeEngine` that talks to the TV) |
| The sound on the TV | `MidiProEngine`, `SoundfontStore`, `KaraokeSession` | nothing |
| The words on the TV | `LyricStage` (backdrop, two lines / words, title at the start, parts settings) | `TvDisplayScreen` (waiting page + the stage) |
| Finding the TV | `BonsoirPlayerDiscovery` pattern, `AppConstants.serviceType` | a second service type `_remotetunes-tv._tcp` (the discovery class gets a `type` parameter) |
| The link | `shelf` + `shelf_web_socket` + `web_socket_channel` (as `PlayerServer`) | `TvDisplayServer`, `tv_protocol.dart` |
| Pairing | the idea of trusted players | a 4-digit code shown on the TV, asked once; the phone keeps the TV's name and a token |

## The messages (JSON text frames over one WebSocket)
Phone to TV: `hello {name, pin | token}`, `load {bytes (base64), title}`, `play`, `pause`, `stop`, `seek {tick}`, `tempo {v}`, `gain {v}`, `bye`.
TV to phone: `welcome {token, tv}`, `denied {why}`, `state {playing, done, tick, total}` (every 100 ms), `loaded`, `error {message}`.
The phone's `TvKaraokeEngine.state()` just returns the last `state` the TV sent, so the phone's own player (words, bar, seek) follows the TV.

## What the owner sees (UX)
**On the phone**
- Karaoke player: a *TV* button (cast icon) in the top bar and in the full-screen bar. Tap: a sheet lists the TVs found on the Wi-Fi (and "Type an address"). The first time, a box asks for the 4 digits shown on the TV. Then the sound moves to the TV (the phone goes quiet), the song carries on from the same second, and the cast icon is filled with the TV's name under it. Tap it again: *Play here again* (it carries on from the same second).
- While on the TV the phone's buttons (play, seek, speed, key, next song) all work as usual: they are sent.
- If the TV goes away (Wi-Fi, off) the phone says so and plays here again from where it was.

**On the TV** (a remote with arrows and OK only; nothing needs typing)
- Starts into a **waiting page**: big "RemoteTunes TV", the name of the TV, the 4-digit pairing code, and "Open Karaoke on your phone and tap the TV button".
- When a song arrives: the song's name big, the artist under it (the same start as the phone), then the words very large, current line bright, next line dimmed, and the background chosen on the phone-style stage (the TV has its own background setting, kept on the TV). Nothing else on the screen: a thin line with the name of the phone at the bottom for the first seconds.
- The back button goes back to the waiting page (the phone is told).
- Text sizes are for a person 3 metres away: current line at least 56 sp on a 1080p screen (the stage scales by the screen height).

**Turning TV mode on**: a TV is detected (it has the Leanback feature) and starts in TV mode by itself. Anywhere else: the main menu > *Use this phone as a TV screen*, or the TV button in the top bar of the karaoke screen.

## Build order (each step: analyze, full tests, commit)
1. Protocol + `TvKaraokeEngine` + `TvDisplayServer` (loopback test with a real socket, no phone needed). (A, B, C core)
2. `TvDisplayScreen` (waiting page, the stage, back) + TV mode switch + Leanback manifest and banner. (A)
3. The phone: discovery sheet, pairing box, the TV button, move the song across, return, lost link. (B, C)
4. Docs (19 checklist, 20, 22 user guide, 24 code map), changelog.
5. On a real TV: not possible here; the checklist in docs/19 lists what to try (the owner has a TV; a phone can also be used as the "TV" for a first check).

## Not in this package
Streaming audio from the phone; playing the phone's music (not karaoke) on the TV; several TVs at once; control from the TV's remote (the phone controls).

## Music cast (added after v1.0.75)
The normal player can cast too (cast button in Now Playing's quick actions). The phone stays the brain: `TvCastController` watches the engine, makes the phone's own speaker silent (`QueueAwareEngine.setSilent`), and tells the TV `cast` (which song, where, playing) and `castState` (every few seconds, and on pause or a jump). The TV fetches the song from the phone's `CastFileServer` (`/cast/audio/<id>`, `/cast/art/<id>`, a key for each cast, byte ranges) and plays it with `CastPlayer` (just_audio); the TV screen shows the cover large, the title, the artist and the time. The TV's remote asks the phone (`toggle`, `next`, `previous`, `seekBack`, `seekForward`). Internet and cloud songs are given to the TV by their own address (`url`, `artUrl`). The words of a library song follow in `castLyrics` and show big beside the cover (`TvDisplay.castLines`). The song that follows is announced with `castNext` and loaded into a second player on the TV (`CastPlayer.preload`), which takes over at once. Not yet: words for internet songs, a true gapless join.

## A broken line

A locked phone or a Wi-Fi hiccup can close the socket with no goodbye. Neither side ends there:

- The TV keeps the song going and waits `holdFor` (6 min) for the phone with the same token, then goes to its waiting page. Its `welcome` says `holds: true`, and `kept: true` when it still has what it was playing.
- The phone (`TvLink`) tries again every 2 s with its token: for 2 min while someone looks at the app, up to 5 min with the phone locked. Changes (`cast`, `load`, …) carry a `serial`; the welcome's `heard` shows what was sent into a dead line, and the song is then sent again. Music whose stream broke meanwhile is fetched again (`CastPlayer.broken`/`reload`). `stay_connected.dart` asks once for Android's battery exemption. Send log shows locks, breaks and how long Android stopped the app. `lost` completes only when it gives up. `back` tells the music cast and the karaoke engine whether to send the song again.
- A deliberate end is said: the TV sends `bye` (Back on the TV, or another phone took over) and the phone does not come back; the phone sends `bye` when it leaves.
- A TV of an older version does not say `holds`, and the phone gives up at once, as before.

## The TV screens (added in 1.0.86; design in docs/tv_screen_design.md)
- **Canvas:** every TV screen is drawn on a 1920 x 1080 picture, scaled into a 5% margin (`_tvSafe`, `tv-fit`), so a TV that cuts its edges loses nothing.
- **Skin:** the phone sends the owner's skin (`TvTo.skin`, `skinToTv`/`skinFromTv` in `tv_models.dart`) when the cast starts and after a broken line; the TV keeps the last (`tv_skin` in its preferences) and draws every new screen with it.
- **Now playing** (`tv_now_playing.dart`): the cover over a blurred copy of itself, song and artist, time, round buttons (previous, play, next, shuffle, repeat) and pills: Lyrics (the words beside the song), Queue (the card "Next in the queue", from `TvTo.castQueue`; OK plays that song with the ask `playItem`), Dark mode. Back closes an open pill first (`registerBack`).
- **Home and search** (`tv_home.dart`): shown when a phone is linked, nothing plays and the phone has sent rows (`TvTo.catalogue`, built by `TvCatalogue`: Tube-oke lists, playlists, recently played, new). Cards ask `open {kind, id}`; search asks `search {q}` and gets `TvTo.results`. The TV types on its own on-screen keyboard (the TextField) or the phone does (`typing` ask opens a box on the phone; `TvTo.searchText` fills the TV's box).
- **Tube-oke** (`tv_youtube.dart`): `TvTo.ytPlay {name, ids}` and the TV runs `WebViewYtPlayer` full screen, with a bar of buttons on a key press. The phone sends it from a Tube-oke card on the TV's home, or from the phone's Tube-oke menu *Play a list on the TV* (`MusicCast.sendYt`). The phone's own music is paused; ending the cast sends `ytStop`.

## Karaoke chosen on the TV (after 1.0.89)
- **TV:** the home screen's *Karaoke* tab (`tv_karaoke.dart`): a search box (a number, a title or a singer; the phone can type for it), rows of songs (number, title, artist). OK sings, the small button reserves. Asks to the phone: `klist {q, offset}`, `kplay {id}`, `kreserve {id}`, `kstop` (Back on a song chosen there: `TvDisplayServer.leaveSong`).
- **Phone:** `TvKaraokeHost` (`tv_karaoke_host.dart`), given to `TvCastController` as `karaoke` (built in `MusicCast`). It answers `klist` with a `list` of kind `karaoke` (40 a page, sorted by title; songs come from `KaraokeShelf`: the song pack and MyKarMid), sends the song as `load`, then `play` once the TV says `loaded`, and sends the next reserved song when the TV's `state` says `done`. The phone's own music is paused first. `unload` tells the TV to put the song away when the cast ends.
- Song numbers are the six-digit ones of the party; typing `145` finds songs whose number starts with 145.
- **Background video:** before each song the host sends `bgv {path, port, key, name, size, send}` (a different video of `RemoteTunes/BGV` each time; no `path` = the TV's own background). The phone's `CastFileServer` hands out `/cast/bgv/<n>?k=<key>` (only files it was asked to give, with ranges). `send: false` (default): the TV plays the address as it goes (`display.bgv`, `VideoPlayerController.networkUrl`). `send: true`: the TV fetches it once into its cache (`tv_bgv`, the last 4 kept) and plays the file; until it is there the TV keeps what it had, and if the fetch fails it streams. Settings: `karaoke_tv_bgv` (on) and `karaoke_tv_bgv_send` (off).
- Not yet: the waiting list is not shown on the TV.

## Connect to my phone (from the TV, after 1.0.90)
- **Phone:** `PhoneDoor` (`phone_door.dart`) tells the network it is there (`_remotetunes-phone._tcp`, Android and iOS only, opened by `musicCastProvider`) and answers `POST /tv/connect {name, port}`. `MusicCast._tvAsked` looks the TV's name up in the tokens the phone keeps (`tv_known`, see `knownTvTokens`), connects to the address the question came from with that token and starts the music cast as the TV button does (`_begin`). Answers: 200 done, 403 the TV is not known (`unknown`), 409 busy (already casting), 502 unreachable, 400 a bad question.
- **TV:** the waiting page (`_Phones`) lists the phones found by `BonsoirPlayerDiscovery(type: phoneServiceType)` (only `TvApp` gives the screen this; a phone used as a TV does not look). A button calls `TvDisplayServer.callPhone`, which says in words what happened.
- A TV can be called only by a phone that was paired with it once; the token is never sent to the TV by the question, the phone uses its own saved one. Anyone on the Wi-Fi could claim a paired TV's name and make the phone say hello to them (with that TV's token): acceptable on a home network.
- Works while the phone's app is awake: a locked or killed app does not answer (related to the lock-drop bug).
