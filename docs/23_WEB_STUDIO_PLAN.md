# Web Studio: the web player in a three-panel layout, playing the cloud songs in the browser

Decided with the owner on 2026-12-04 (his answers: both modes with a switch; the cloud keys may be typed once into the browser; all three panels matter and must be resizable). **Milestone 1 is built (2026-12-04):** `lib/web/studio/` (`panel_layout.dart` the resizable panels with remembered widths, `studio_library.dart`, `studio_shell.dart` the top bar, library, songs table, right panel with the cover and a lyrics preview, and the bottom bar), shown by the web page when it is connected and the window is at least 960 px wide (narrower: the old page). It runs over the other phone's library through `RemoteSession`. `tool/studio_demo/main.dart` shows it with made-up songs in a browser (`fvm flutter run -d web-server -t tool/studio_demo/main.dart --web-port 8099`; clear the page's service worker if an older build shows). **Milestone 2 is built (2026-12-04):** *Play here*. `browser_audio.dart` (the browser's sound through `just_audio`, behind a small interface), `cloud_session.dart` (`CloudPlayer`: the catalog, the queue, shuffle, repeat, volume, seeking, lyrics from LRCLIB; it is a `PlaybackSession` and its `CloudMusicSource` serves the library to the screen; a song's number is its place in the catalog), `cloud_studio.dart` (reads the cloud settings kept in the browser, loads `catalog.json` from the public address, shows the studio; says what to do when there is no address or the library cannot be read; the *Play here / Control phone* switch). In a wide window the page opens in the mode last used; not connected to a Player, a button on the connect page plays the cloud songs here. The web build compiles (`flutter build web`), and the browser played and showed the time of a real song in a trial with public sample songs (`tool/studio_demo/cloud_main.dart`). **Milestone 3 is built (2026-12-04):** the right panel has three tabs: *Now playing* (cover, title, the lyrics preview, which opens the whole lyrics when tapped), *Lyrics* (all the words, the line being sung lit and kept in view, a tap on a line seeks to it; plain lyrics shown as text) and *Queue* (what is queued with the song playing marked and *Next up*; a tap plays that one; read again when the queue or the song changes, through `queueRevision`). **Later the same day:** the page opens on its own player (Play here is the default); full-screen lyrics (`web_lyrics_stage.dart`, the shared `LyricStage`, from the bar or the Lyrics tab); *Upload songs* in the cloud studio (the existing `uploadPickedSongs` flow, then the library is read again); the browser sound stops the old song before it loads a new one and a late start gives way to a newer one. Not yet built: the whole lyrics (done) and the queue in the right panel (3), keyboard, narrow tabs, row menus (4).

## What it is
The web page (GitHub Pages, `lib/web/`) today is a narrow remote control (max 820 px) with a Cloud Library page that plays *on the connected Player*. The owner liked the layout of a desktop music web player (a library on the left, the content in the middle, the song playing on the right, the controls along the bottom) and wants it for RemoteTunes, and wants the page to **play his Cloud Library songs in the browser itself**.

**Copy the layout, not the look.** The three-panel arrangement is a common pattern; RemoteTunes' own colours, icons, name and fonts are used. No other service's logo, green, icons or fonts.

## The two modes (a switch in the top bar)
- **Play here:** the browser plays the cloud songs itself (an audio element; the songs are read from the bucket by their public links, the catalog `catalog.json` as the phone app does). The queue, shuffle, repeat, volume and seeking live in the page.
- **Control the phone:** the page controls the connected Player as now (its library, queue, Ambience).

## One screen over both: `PlaybackSession` + `MusicSource`
Both modes are shown by the same three-panel screen, written against `PlaybackSession` (state and transport) and `MusicSource` (songs, playlists, artists, albums, queue; `lib/core/session`, `lib/features/music/music_source.dart`). The phone mode already has `RemoteSession`. Play-here mode gets a `CloudBrowserSession` (a `PlaybackSession` and a `MusicSource` over `CloudCatalog`; the int song ids of the interface are the position in the catalog; what a cloud song does not have, such as folders or genres groups, answers with nothing).

## The panels (each draggable at its edge; widths kept in the browser)
1. **Left, Your Library:** chips *Playlists / Artists / Albums*, a filter box, the list with a cover and a line of text each; the one playing is marked. Can be made narrow (icons only) and wide.
2. **Middle:** a header (cover mosaic or cover, the name, how many songs and how long), the big play button, then a table: number, title with cover and artist, album, date added, length. Click plays; double-click plays from there; a menu on each row (queue, add to a playlist, edit). Search from the top bar shows its results here.
3. **Right, Now playing:** the cover, title, artist, a lyrics preview (LRCLIB, which allows browsers) that opens to the whole lyrics, and the queue; can be hidden.
4. **Bottom bar:** the song with its cover, shuffle, previous, play/pause, next, repeat, the position bar with times, the queue button, the volume.
Narrow windows (a phone's browser): the panels become tabs (the existing page keeps working).

## The cloud keys in the browser
The page is public, so **no key is ever in the page**. The owner types the account id, bucket, access key and secret once (`CloudSettingsScreen` already does this on the web) and they stay in this browser's storage only. Reading songs needs only the public links; the keys are needed to change things (as now). The bucket must allow the page's address in its CORS settings (the web upload already needs this).

## Offline files (no cloud)
When the Cloud Library cannot be reached, the switch *Online / Offline files* (top bar) plays files from the computer: *Open a folder* or *Pick songs* (`pickLocalSongs`, `web_file_picker.dart`). Each file gets a `blob:` address (`URL.createObjectURL`), `localCatalog` (`local_files.dart`) makes a catalog from the folder and file names (`Artist/Album/01 - Title.mp3`), and the same `CloudPlayer` and `StudioShell` show and play it (`CloudConfig.urlFor` passes a `blob:` key through). Nothing is uploaded; the songs are forgotten when the page closes. No editing, no playlists.

## Milestones
1. **Shell:** the resizable panels, the top bar with the mode switch, the bottom bar; wired to `PlaybackSession`/`MusicSource`; *Control the phone* mode working through the new screen.
2. **Play here:** `CloudBrowserSession` (the catalog, playing in the browser, queue, shuffle, repeat, volume, seek, the browser's media keys and tab title), the library and playlists of the cloud shown.
3. **Right panel:** the cover, lyrics preview and the whole lyrics (synced when LRCLIB has them), the queue; hide/show.
4. **Polish:** keyboard (space, arrows), remembered sizes and last mode, a narrow-window layout, the table's sorting and the row menus, an empty-state when the cloud is not set up.
Each milestone is checked in a browser (Playwright) and by the usual tests; the web safety test (no `dart:io` in the web graph) stays green.

## To check first
- The bucket's CORS and the `catalog.json` link from the page's address (the upload already works from the page, so probably fine).
- That `just_audio` on the web plays the owner's songs from the public links (seeking needs range requests: R2 supports them).
- The phone's browser size: the layout switches by width.
- [ ] **Web, offline songs:** a song's menu > *Upload to the cloud…* opens the review with the edited title/artist/album and cover; a song the cloud already has starts unticked; without the R2 keys it says to set them up first; after uploading, switch to Online and it is listed.
