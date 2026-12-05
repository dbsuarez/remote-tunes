# RemoteTunes: redundancy audit

Written 2026-12-05 (after v1.0.72), and **done the same day (v1.0.73)** except where an item says *left*. The notes below say what was
found; the status line at the end of each says what was done. The tests (`fvm flutter test`) were the safety net. How it was found: a script that looks for the same eight
lines in two places (`lib/`, not generated files), a script that looks for declarations that nothing else uses, and reading the
hits. The owner's worry was right: several things were written a second (and third) time instead of reused. Most of the copies are
from the lyrics stage and the web studio, which were built fast.

Order = what is worth doing first (most copies, most risk of the copies drifting apart).

## A. Same code in several places (merge into one)

### A1. The words of a song as lines, and the clock that moves them (3 copies, 4th partly)
`_follow` + `_loadLyrics`/`_load` + the 150 ms position clock + "untimed words spread over the song" is written three times:
- `lib/features/music/landscape_player.dart` (`_follow`, `_loadLyrics`, `_clock`)
- `lib/web/studio/web_lyrics_stage.dart` (`_follow`, `_load`, `_clock`)
- `lib/features/music/lyrics_stage_page.dart` (`_build`, `_onTick`, `_clock`; takes the lines from the Now Playing card)

Same rules each time (parse the LRC, else spread the plain lines over the song, positions about once a second filled in by a
clock). **Merge:** one `StageLyricsFollower` (a small `ChangeNotifier` or mixin in `lib/features/karaoke/`) that owns the lines, the
`timed` flag, the `ValueNotifier<int>` position and the loading; the three screens only pass a session/tick and build `LyricStage`.
The same fix then applies to all three (this session needed the same change in each: the background picker, the per-player
background). Test it once. Risk: low. Gain: about 150 lines and no more "forgot the second screen" (the browse button was missing
in `landscape_player.dart` for exactly this reason).

### A2. The two night screens
`lib/features/ambience/ambience_night.dart` and `lib/features/music/night_screen.dart` (18 duplicated windows): the dark clock
screen (dim the display, stay awake, immersive mode, the clock ticking, tap to show buttons for 6 s, the `_do` wrapper). Only the
middle (the line of text and the buttons) differs. **Merge:** one `NightScaffold(lineBuilder, buttons)` in `lib/core/widgets/`.
Risk: low (two widget tests exist).

### A3. Small formatters written again in every file
- **Sizes** (`_size(bytes)` giving "12 MB"/"1.2 GB"): `cloud_web_upload.dart:149`, `cloud_upload_flow.dart:163`,
  `cloud_library_view.dart:435`, `ambience_journey_view.dart:647`, `backup_files.dart:170`, `backup_screen.dart:403`,
  `insights_screen.dart:461`. Seven copies with slightly different roundings. **Merge:** one `formatBytes` in `lib/core/`.
- **m:ss clocks** (`_clock(seconds)`): `landscape_player.dart:366`, `karaoke_player.dart:137`, `ambience_journey_view.dart:27`,
  `ambience_sbg_view.dart:21`, `studio_shell.dart:23`, while `formatDuration` already exists in `core/widgets/playback_widgets.dart:25`.
  **Merge:** use `formatDuration` (add a `double` overload for karaoke) everywhere.
- **`two(n)` zero padding for dates**: `backup_files.dart`, `backup_screen.dart`, `ambience_backup.dart`, `ambience_view.dart` (twice),
  `sigv4.dart`, `online_history_source.dart`, `tag_cleanup_screen.dart`. **Merge:** one `twoDigits`/`formatStamp` helper (the
  sigv4 one must keep its exact output; keep that one local).

### A4. Dialogs written again
- **"Playlist name" dialog:** `music_browser.dart:724`, `queue_view.dart:234`, `playlist_picker.dart:90`, `cloud_library_view.dart:1177`
  (and `askPlaylistName` for karaoke in `karaoke_playlist_ui.dart`). **Merge:** one `askName(context, title, hint, initial)`.
- **Upload review**: the phone (`cloud_upload_flow.dart`) and the web (`cloud_web_upload.dart`) each have their own review window
  and their own `_size`. They differ in where the details come from, not in what they show. **Merge** after A3: one review widget
  taking a list of candidates (the web one already works that way; the new offline upload reuses it).

### A5. Wrappers that forward a long list of settings
`NowPlayingView` (`music/now_playing_view.dart`) and `LocalNowPlaying` (`player/local_now_playing.dart`) repeat eleven
visualizer/landscape/lyrics-stage parameters (11 duplicated windows), and `app_shell.dart` passes them again through `_Active`.
Every new setting (this session: `lyricsStage`, `lyricsStagePortrait`) needed edits in all of them. **Merge:** one small
`NowPlayingOptions` value object passed down instead of the individual fields.

### A6. Smaller repeats (low priority)
- `playback_widgets.dart:216-236`: the "loading / error" block repeated inside the same file (11 windows): one `_StatusLines` widget.
- `controller_screen.dart` and `web/web_app.dart`: the same "Room code" field with the same formatters (7 windows): one
  `RoomCodeField` in `core/widgets/` (the web page already imports controller code).
- `music_browser.dart` / `library_search.dart` / `folder_tree.dart` / `queue_view.dart`: the same selection-bar and song-row bits.
- `crossfade_backend.dart` / `soloud_backend.dart` / `audio_backend.dart`: the same few lines of end-of-song bookkeeping (3 windows).
- `group_info_dialog.dart` / `song_info_dialog.dart`: the same "label: value" rows.

## B. Code nothing uses (delete, or keep only if a test is the reason)
Used by nothing in `lib/` (some only by a test):
| Where | What | Note |
|---|---|---|
| `providers/providers.dart:23` | `connectionHistoryProvider` | not used anywhere (not even in a test): delete |
| `data/repositories/library_repository.dart:827` | `watchSongs` | only tests; the screens page the songs another way |
| `data/repositories/library_repository.dart:653` | `hasDuplicate` | only a test; import uses its own check |
| `features/ambience/ambience_journey_builder.dart:48` | `copyWithAmbient` | only tests |
| `features/ambience/ambience_journey_render.dart:16` | `journeyFileBytes` | only tests |
| `features/external/external_app_engine.dart:251` | `selectApp` | only tests |
| `features/group/calibration_analysis.dart:211` | `locateOne` | only a test |
| `features/karaoke/karaoke_session.dart:190` | `wordsSung` | only tests |
| `features/karaoke/soundfont_store.dart` | `downloadMuseScore`, `hasMuseScore`, `deleteMuseScore`, `museScoreFile` | the MuseScore bank is now one of the listed fonts (`downloadableFonts`); the older single-purpose helpers look left over |
| `features/tagging/tag_cleanup_service.dart:446` | `clearSuggestions` | only a test |
| `web/studio/local_files.dart:16` | `localCatalog` | the studio uses `readLocalLibrary`; only tests use this |
| `features/player/playback_engine.dart` | `tickForTest` | a test hook (fine) |

Before deleting any of these, check the test that uses it still says something worth keeping (if the test only checks the unused
function, delete both). `fill_middle.dart` overrides and `debugDropConnection` are framework/test hooks and stay.

## C. Not duplicates (looked at, left alone)
- The **Studio engine** (`soloud_backend.dart`) and the **crossfade backend** look alike but do different jobs (one engine, one
  two-player fade); the shared lines in A6 are bookkeeping only.
- `PlaybackSession` implementations (`LocalSession`, `RemoteSession`, `CloudPlayer`) repeat method names by design: it is the
  interface that lets one screen drive any of them.
- Generated code (`*.g.dart`) was left out.

## D. Big files worth splitting (not duplicates, but they hide them)
`ambience_view.dart` (3600 lines), `music_browser.dart` (2100), `ambience_controller.dart` (1900), `player_server.dart` (1870),
`settings_screen.dart` (1780). Duplicates are most likely to hide here; split by screen section when touching them.

## Status (v1.0.73)
- A1 done: `lib/features/karaoke/stage_lyrics.dart` (`StageLyricsFollower`, `StageClock`, `stageLinesOf`).
- A2 done: `lib/core/widgets/night_shell.dart` (`NightShell`); both night screens are thin.
- A3 done: `lib/core/format.dart` (`formatBytes`, `twoDigits`, `formatDay`, `formatDayTime`); m:ss clocks use `formatDuration`/`formatTotalTime`. (`sigv4.dart` keeps its own padding on purpose.)
- A4 done: `lib/core/widgets/name_dialog.dart` (`askName`, `NameDialog`) replaces seven name windows; upload: `catalogForUpload`, `showUploadKeysNeeded`, `UploadReviewFooter` in `cloud_upload_ui.dart`. *Left:* the phone and the web review lists themselves (they differ: ticks only vs editable fields).
- A5 done: `NowPlayingOptions` in `now_playing_view.dart`, built once in `app_shell.dart`.
- A6 done: `RoomCodeField`, the loading/error block of the player card. *Left:* the cover-picking part of the song-info and group-info windows, the end-of-song bookkeeping of the audio backends, the selection bars of the music lists (each is entangled with its own state; merge when one of them is next changed).
- B done: removed `connectionHistoryProvider`, `watchSongs`, `hasDuplicate`, `locateOne`, `wordsSung`, `clearSuggestions`, `localCatalog` and the four MuseScore wrappers (tests moved to the general calls). *Kept:* `selectApp` (the plumbing for choosing which app External Control follows; no button yet), `copyWithAmbient` and `journeyFileBytes` (used by many tests as helpers).

## Suggested order
A1 (biggest, and caused real bugs) → A3 (mechanical, safe) → A2 → A4 → A5 → B → A6. Each as its own commit with the full suite green.
