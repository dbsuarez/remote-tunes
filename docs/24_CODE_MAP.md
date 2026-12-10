# RemoteTunes: code map

A short map of how the code is put together and where things are, for starting a session without searching the whole project. It is
not a list of every file. (The network side is in [02](02_ARCHITECTURE.md) and [04](04_NETWORK_PROTOCOL.md); what is built is in
[20](20_NEXT_TASKS.md); what the owner has tried on a phone is in [19](19_PHONE_TEST_CHECKLIST.md).) Written 2026-12-05 at v1.0.70; kept up to date to v1.0.97.

**Before writing a helper, dialog or screen part, look here first (merged on 2026-12-05, see [25](25_REDUNDANCY_AUDIT.md)):** sizes, dates and clocks: `core/format.dart` and `formatDuration` in `core/widgets/playback_widgets.dart`; asking for a name: `core/widgets/name_dialog.dart`; the room-code box: `core/widgets/room_code_field.dart`; the dark clock screens: `core/widgets/night_shell.dart`; the words and clock of the lyrics stage: `features/karaoke/stage_lyrics.dart`; background pictures/videos: `features/karaoke/stage_backdrop.dart`; Now Playing settings: `NowPlayingOptions`; upload helpers: `features/cloud/cloud_upload_ui.dart`.

**Something wrong on the TV?** Ask for the file that *Send log* makes: `features/tv/tv_log.dart` (what is remembered), `tv_log_file.dart` (the file).

## One app, three ways to run it
- **Player** (the phone that has the music): the app, `lib/main.dart`. It plays, keeps the library (Drift database), and serves
  Controllers.
- **Controller**: the same app on another phone, driving a Player over local Wi-Fi or an online relay (Supabase).
- **Web**: `lib/main_web.dart` → `lib/web/`. A browser page (GitHub Pages) that is a Controller, and can also play the owner's
  **Cloud Library** (songs in his own Cloudflare R2 bucket) in the browser. It must not use phone-only code (`dart:io`, drift,
  just_audio's platform parts...): `test/web_safety_test.dart` checks the web import graph.

## Folders of `lib/`
| Folder | What is in it |
|---|---|
| `core/` | Things shared everywhere and free of UI state: the protocol (`protocol/`), models, the router (`router/app_router.dart`, go_router), theme and skins, `session/playback_session.dart`, lyrics parsing (`lyrics/lrc.dart`), widgets used by many screens |
| `data/` | The Drift database (`database/`) and repositories (`settings_repository.dart`, `library_repository.dart`) |
| `providers/` | Riverpod providers: `connection_providers.dart` (the player core, the Controller client), `library_providers.dart`, `shell_providers.dart` |
| `features/` | One folder per feature (below) |
| `web/` | The web page: `web_app.dart`, `web_storage.dart`, and `studio/` (the three-panel studio) |

## Features (`lib/features/`)
- **`player/`**: playback on the Player. `player_core.dart` (what lives as long as the app), `queue_playback_engine.dart` (the queue
  and everything about a song changing), `audio/` (the sound itself, see below), `eq/` (equalizer, effects), `server/` (the
  WebSocket and relay server that answers Controllers), `local_session.dart`, `lyrics_service.dart`, `sleep_timer.dart`.
- **`controller/`**: the Controller side: `controller_client.dart` (connection and commands), `remote_session.dart`.
- **`music/`**: the library screens and Now Playing: `now_playing_view.dart`, `music_source.dart` (see below), `lyrics_view.dart`,
  `landscape_player.dart` (the sideways Now Playing), queue and search screens.
- **`library/`**: importing, scanning folders, the file browser (`folder_browser.dart`), tags.
- **`ambience/`**: Ambience (layered sounds), **Journeys** (binaural/isochronic/solfeggio over time) and **SBG sessions**.
  `ambience_controller.dart` is the brain, `ambience_view.dart` the screen (both very large), `ambience_phone.dart` the SoLoud
  engine and files, `ambience_commands.dart` + `ambience_remote.dart` the remote control of it, `ambience_journey_*`, `ambience_sbg_*`.
- **`karaoke/`**: `.kar`/`.mid` songs: `midi_file.dart` (reader, key change), `karaoke_engine.dart` (FluidSynth through
  `flutter_midi_pro`), `karaoke_session.dart`, `karaoke_player.dart`, `karaoke_library.dart`, `song_pack.dart` (the numbered song pack: `songs.rtidx` + `songs.rtpack`; small packs of your own are read from `RemoteTunes/MyPacks` and joined to it; rebuilt with `tool/rebuild_pack.ps1`, see docs/27), `karaoke_shelf.dart` (all songs the TV and the stage can look up), `karaoke_playlists.dart`,
  `soundfont_store.dart`; and the **full-screen words**: `lyric_stage.dart` (`LyricStage`, `StageWords`, `StageTwoLines`),
  `stage_backdrop.dart` (moving colours, picture, video, placement), `backdrop_fit.dart`. The stage is also used by the sideways player,
  the web studio and the full-screen lyrics of Now Playing.
- **Party mode (`karaoke/party_*`)**: `party_flow.dart` (one song after the other: opening, announcing, singing, scoring), `party_tv.dart` (the party's TV), `party_stage.dart` (the stage: countdown, BGV rotation, top line, score card, score sound),
  `party_rules.dart` (queue limits, scoring, settings kept in prefs `party_*`), `party_server.dart` + `party_page.dart` (the guest web
  page), `party_panels.dart` (host panel and Karaoke settings), `karaoke_keypad.dart`, `karaoke_reservations.dart` (the waiting list),
  `voice_numbers.dart` (spoken digits from `RemoteTunes/Vocal Numbers`), `score_sound.dart` (the sounds after a song: `RemoteTunes/Score`, and the cheer from `RemoteTunes/Applause`), `party_host_page.dart` (the host's page for a second phone, behind the host key of `PartyServer`), `party_songbook.dart` (the guest Songbook), `party_suggest.dart` + `score_card.dart` (the idle table and the score card, also drawn on the TV), `key_memory.dart`, `song_reports.dart`, `announce_speech.dart`.
- **`tv/`**: TV mode (docs/26): `tv_app.dart`/`tv_home.dart` (the TV's own app: Library, Karaoke, YouTube tabs), `tv_display_server.dart` (the TV
  side of the link: commands, waiting for a phone that went away, the background video), `tv_link.dart` (the phone side), `tv_cast_controller.dart`
  + `music_cast.dart` (casting music from a phone), `tv_karaoke_host.dart` (the phone answering the TV's Karaoke tab), `phone_door.dart` ("Connect
  to my phone" from the TV), `cast_file_server.dart` (files and background videos served to the TV), `tv_protocol.dart` (the messages).
- **`cloud/`**: the Cloud Library: `cloud_service.dart` (catalog `catalog.json` + files in R2), `r2_client.dart`, `sigv4.dart`,
  `cloud_library_view.dart` (the page), `cloud_song_edit.dart`, `cloud_web_upload.dart`.
- **`shell/`**: `app_shell.dart` (tabs, drawer, mini player), help, launcher shortcuts. **`settings/`**, **`update/`** (self-update from
  GitHub Releases; `assets/changelog.md` is what *What's new* shows and the release notes), **`online_library/`** (Jamendo), **`group/`**
  (group play), **`insights/`**, **`backup/`** (`backup_prefs.dart`: which lists and settings from shared preferences go in a backup; add a new one there), **`tagging/`**, **`external/`** (other music apps).

## The pieces that connect things (learn these first)
- **`PlaybackSession`** (`core/session/`): what a Now Playing screen drives: state, play/pause/seek/next, lyrics, cover. Three
  implementations: `LocalSession` (this phone), `RemoteSession` (another phone) and `CloudPlayer` (the browser, `web/studio/`).
- **`MusicSource`** (`features/music/music_source.dart`): the library and the queue behind a screen (songs, playlists, artists,
  albums, queue). `LocalMusicSource`, `RemoteMusicSource`, `CloudMusicSource`. A screen written against these two works for all three.
- **`AudioBackend`** (`player/audio/audio_backend.dart`): what makes the Player's sound: `JustAudioBackend` (+ `CrossfadeBackend` with two
  of them) or `SoLoudBackend` (the **Studio engine**, chosen in Settings at start). Android effects (equalizer, bass boost, reverb)
  are in `EffectsSupport.kt` / `LoudnessSupport.kt` under `android/`. The usual engine does **not** use just_audio's own effects
  (they broke loading on some phones). `third_party/flutter_soloud/` is a copy of the package with our own equalizer filter (see its `README_REMOTETUNES.md`).
- **One song menu:** `SongMenuButton` (`music/group_menu.dart`) is the ⋮ of every song row; a source that is `OwnLibrary` also gets edit, audiobook and remove (phone code in `music/local_song_actions.dart`).
- **Play on a computer** (`lib/features/computer/`): `computer_server.dart` (serves the web player and the library, behind six digits), `computer_share.dart` + `computer_screen.dart`. The web side is `web/studio/phone_api.dart` + `phone_studio.dart`. *In-sync with the phone*: the page controls the phone over the Controller protocol (`PlayerServer`, `/phone/control`) and sounds what the phone says (`computer_speaker.dart` + `tv/tv_cast_controller.dart`, `/phone/speaker`; the page's end is `web/studio/phone_follow.dart`). Crossfade on the page is `CrossfadeAudio` in `web/studio/browser_audio.dart` (two players that sound like one), used by `phone_follow.dart` (told by the phone: `fadeMs`, `fadeAtMs`, `fadeOverMs`) and by `cloud_session.dart` (setting in `web/web_crossfade.dart`). A TV and a computer share the ports in `tv/cast_ports.dart`. The choice both web pages offer is `web/play_where.dart`; on the internet page, the ways that need the phone's page ask the phone (`computerLink` command) and jump there with `core/computer_hop.dart`. The page is packed into the app by `tool/build_web_player.ps1` (also a step of `release.yml`).
- **Staying alive with the screen locked:** `core/keep_alive.dart` + `KeepAliveService.kt` (computer and TV links).
- **A queue opens at the song playing:** `music/opens_at_playing.dart` (the Queue tab does it itself in `queue_view.dart`).
- **`AmbienceEngine` / `AmbienceFiles` / `PcmSynth`** (Ambience), **`KaraokeEngine`** (karaoke), **`BrowserAudio`** (web): the small
  interfaces that keep the real audio out of the logic, so tests use fakes.
- **`PlayerCore`** (`player/player_core.dart`) is created by `playerCoreProvider`; the server answers Controllers from it.

## How the web studio is built (`lib/web/studio/`)
`StudioShell` (three resizable panels, top bar, bottom bar, narrow pages) is written only against `PlaybackSession` + `MusicSource`.
`web_app.dart` shows it over a phone (`RemoteSession`) or over the cloud (`CloudStudio` → `CloudPlayer` → `BrowserAudio`/just_audio).
Offline files (no cloud): `local_files.dart` + `pickLocalSongs`. Panel widths: `panel_layout.dart`. Full-screen lyrics: `web_lyrics_stage.dart` (`LiveSession` tells it of every change). Plan: [23](23_WEB_STUDIO_PLAN.md).

## Working here
- **Run things** (Windows, PowerShell): `fvm flutter analyze`, `fvm flutter test --timeout 120s -r failures-only` (about 2,500 tests,
  a few minutes; set `$env:TEMP`/`$env:TMP` to `D:\tmp`), then stop only leftover `flutter_tester` processes (never `Stop-Process` every `dart`: VS Code's analysis server, DevTools and Flutter daemon are `dart.exe` too, and killing them makes the Dart extension show "Restart Extension"). A trial on the phone:
  `powershell -NoProfile -File tool\preview.ps1` (builds, installs over the app, keeps data). A look at the web studio with made-up songs:
  `tool/studio_demo/`.
- **Release:** the version comes from the git tag (`v1.0.N`); the Release workflow builds the APK and uses `assets/changelog.md`
  for the notes; `pages.yml` deploys the web page on a push to `main`. **Tag and push only when the owner says "push and tag".**
- **Docs to keep in step with a change:** `19` (what to try on a phone), `20` (what is built), `22` (the owner's guide, also shown in
  Help), `assets/changelog.md` (a new heading per version).
- **Never commit** the untracked owner docs (`docs/remotetunes-*.md`, `docs/sleep_timer/`) or the git-ignored secrets
  (`docs/Freesound.txt`, `cloudflare_r2.txt`, `jamendo.txt`): add files by name, not `git add docs`.

## Things that have bitten
- Tests: animations that never stop (`Aurora`, fireflies) make `pumpAndSettle` time out: tests use a plain background and
  `test/flutter_test_config.dart` holds some still. A `rootBundle` read kept from an earlier test never answers (`evict` it).
  Real file or network work needs `tester.runAsync`. A lazy list builds only what is on screen: scroll to it before looking for it.
- Shell: a backslash escape (`\n`) inside a heredoc becomes a real character; write such files with the editor tool. Files here use CRLF
  on disk: edit with scripts that keep it.
- The web graph: anything imported by `main_web.dart` must be web-safe (`dart:io` only in the allow-list of `web_safety_test.dart`).
- Android: the phone's equalizer can be missing (never let it stop a song); the karaoke synthesizer and SoLoud both ship codec
  libraries (`pickFirsts` in `android/app/build.gradle.kts`); `AndroidManifest` no longer locks portrait (the app does in `main.dart`).
- Very large files worth splitting some day: `ambience_view.dart` (3,600 lines), `ambience_controller.dart` (1,900), `studio_shell.dart` (1,400).
- **TV mode** (`lib/features/tv/`, docs/26): `tv_protocol.dart` (the messages), `tv_models.dart` (skin, queue, cards), `tv_catalogue.dart` (the phone's rows, search, choosing), `tv_now_playing.dart`, `tv_home.dart`, `tv_youtube.dart`, `tv_widgets.dart` (the TV's own screens, see docs/26), `tv_display_server.dart` (the TV: websocket, pairing code, plays through its own `KaraokeEngine`), `tv_karaoke_engine.dart` (the phone: a `KaraokeEngine` that is a TV), `tv_display_screen.dart` (waiting page, the stage, remote keys), `tv_picker.dart` (list of TVs, the digits), `test/tv/tv_crop_test.dart` draws every TV screen with long titles and large letters and fails on anything cut off (add a new screen there). `tv_app.dart`/`tv_device.dart` (a TV starts into the TV screen; `TvSupport.kt` says whether it is a TV). Karaoke tags: `MidiFile.withTags` + `karaoke_tags.dart`. `core/network_addresses.dart` is the one list of the device's IPv4 addresses.
- **Music cast** (`lib/features/tv/`): `tv_link.dart` (the phone's connection, shared by karaoke and the cast), `tv_cast_controller.dart`, `cast_file_server.dart`, `music_cast.dart` (Now Playing's ⋮ > *Play on a TV*), `cast_player.dart` (the TV's player).
- **Tube-oke (YouTube; the name is the `youtube_name` setting)** (`lib/features/youtube/`): `youtube_screen.dart` (links, search, dim mode), `youtube_player.dart` (YouTube's IFrame player in a web view; it must stay on show and pauses when the app is left), `youtube_session.dart` (drives the app's own `NowPlayingView`: its `picture` takes the cover's place; queue names from YouTube's oEmbed), `youtube_search.dart` (Data API, the user's own key: search, and the videos of a playlist), `youtube_browser.dart` (YouTube's mobile site in a web view; a script catches taps on videos and reports the page), `youtube_names.dart` (titles of videos, kept), `youtube_lists_screen.dart` (the owner's lists: make, rename, delete, take out, reorder), `youtube_lists.dart` (saved lists and the functions that change them; `assets/local/` carries personal ones into local builds, never committed). Brightness and keep-awake: `ScreenSupport.kt`.
