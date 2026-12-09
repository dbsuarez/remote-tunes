# The new TV screen (Tube-oke and music), design

Status: built (steps 1 to 4) in 1.0.86; waiting for a trial on a real TV.
Reference: the owner's photos in `docs/spotify_tv/` (layout ideas only). The look is our own: no Spotify name, logo,
green, or artwork; our own colours (the app's blues/violets), our own icons and words.

## What the owner asked for (2026-12-09)
- The TV browses by itself with its own remote (Home / Search / Library, rows of cards), like a TV music app.
- First version: the now-playing look, the queue card, a home with rows, and Tube-oke video playing on the TV.
- A Tube-oke list reaches the TV when the phone plays it (the phone sends the video ids).

## The one thing to know first
The TV has no music or lists of its own. "Browsing by itself" therefore means: the TV shows the phone's catalogue
(lists, playlists, recent songs) and asks the phone to play what you pick. The phone must stay linked. This is why the
open "TV link drops when the phone locks" bug matters more: browsing with a dead link shows nothing. Plan: finish
testing that fix on the real TV in step 1.

## Approaches
1. **Remote-control UI on the TV over the existing link (recommended).** Add messages `browse` / `catalogue`
   (TV asks, phone answers with rows) and `ask play <id>`. The phone does the playing as it does now (cast / karaoke),
   or, for Tube-oke, sends the video ids to the TV, which runs the YouTube player itself. Smallest, reuses TvLink.
2. **TV keeps its own copy of the lists** (import the Export file on the TV, sync the music list). Works with the phone
   away, but two copies to keep in step, and music files still need the phone's file server. Later, if wanted.
3. **TV logs into the owner's cloud library directly.** Blocked: Cloud work is paused until the office network is fixed.

## Build order (each step: analyze, full tests, commit, preview on the TV)
1. **Now-playing screen** (cast view): big cover over a blurred copy of itself, title/artist at the bottom left, thin
   progress bar, round buttons (previous, play/pause, next, shuffle, repeat), pills (Lyrics, Queue, Dark mode). Remote
   D-pad focus on every button. Replaces today's cover-and-title screen. Phone sends the queue so the card can show it.
2. **Queue card** on the right: "Next from <list>", thumbnails, title, artist; focus ring; OK jumps to that song.
3. **Home with rows**: top bar (mini player, Home, Search, Library), a header banner for the focused card, rows
   ("Your Tube-oke lists", "Your playlists", "Recently played"). Search types through the phone's keyboard (the TV
   remote has no keyboard) using the existing Web Remote idea: the phone shows a text box.
4. **Tube-oke on the TV**: message `ytPlay` (ids, start, paused). The TV runs the existing `WebViewYtPlayer` full
   screen with our now-playing look around it; it reports title, position and index back to the phone, and the remote's
   buttons ask the phone/TV as for music. The TV must be online; the phone can lock once playing (to be tested).

## Safe area
Done in 1.0.86: every TV screen is drawn on a 1920 x 1080 canvas scaled into a 5% margin. All new screens go inside
that canvas; sizes are in canvas pixels and text is never wider than its column (ellipsis).

## Not in the first version
Podcasts/audiobooks tabs, accounts, recommendations, "Upgrade" or profile buttons, TV-side library of its own,
karaoke song browsing on the TV (karaoke keeps being started from the phone).

## Decisions (owner, 2026-12-09)
- **Colours: reuse the app's skins**, so the owner decides. The TV screens take their colours from the chosen skin
  (the phone tells the TV which one it uses; the TV keeps the last it was told).
- **"Dark mode" pill**: yes, a dimmed screen for night viewing, like Tube-oke's dim button.
- **Search: both.** Type on the phone (it shows a text box while the TV is searching) and on the TV's own on-screen
  keyboard. Whichever types first fills the same search box.

## Next: the TV like the web player (agreed 2026-12-09, not built)
Goal: the TV is used like the web player, with a remote. All three parts are wanted; no order was chosen (build the library first, it is the smallest).
- **Sound is always on the TV** (as casting does now); the TV does not control the phone's speaker.
- **Navigation:** top bar (Home, Library, Search, Karaoke, Tube-oke, Queue) and a mini-player strip on every screen; the existing now-playing screen opens from it or from the remote's media key.
- **Library** (left: Playlists, Artists, Albums, Genres, Years, Folders, Favorites, Recent; right: songs). First row of each list: Play all and Shuffle. OK plays a song; long OK or a "..." button gives Play next, Add to queue, Add to playlist, Go to artist/album. A-Z jump rail, and fast-forward/rewind keys page through long lists.
- **Data:** tunnel the existing player commands (the ones the web player and the Controller use: songs, groups, folders, playlists, lyrics, queue, favorites) over the TV link as an `rpc` message, so nothing is written twice. The phone already trusts the TV after pairing.
- **Queue:** viewable and jumpable only (no editing on the TV).
- **Karaoke from the TV:** list songs, search, playlists, start one. Needs the karaoke session split from the phone's karaoke screen so the phone can start a song with no screen open.
- **Connect from the TV:** a "Connect to my phone" button on the waiting page for a phone it already knows (token); works only while the phone's app is awake; otherwise say so and show the four digits. Related to the open lock-drop bug.
