# Phone test checklist

## Start here: 20 checks for a party night

Do these and leave the rest of this file alone until something looks wrong. About an hour. Tick a box, or write next to it what you saw.

### A. One phone, no TV (about 25 minutes)
- [ ] **1. Make a new backup first.** Menu > *Backup* > make one, and keep it. Old backups do not hold your Tube-oke lists or karaoke playlists.
- [ ] **2. Music plays.** Play a song, press Next twice, lock the phone for a minute: the music goes on.
- [ ] **3. A party song from start to end.** Menu > Karaoke, start a party, reserve two songs: *Next up*, 3-2-1, the words in two rows, the score, then the second song by itself.
- [ ] **4. Pause a karaoke song**, wait, play: it goes on from the same place.
- [ ] **5. Stop** in the middle of a song with another one waiting: no score, the next song starts.
- [ ] **6. Key and speed:** change both during a song: the sound follows, the words stay in time.
- [ ] **7. Background video and fonts:** the words are easy to read over the video. *Lyrics font*: pick Proxima Nova or PapaYo.
- [ ] **8. End Session:** tonight's scores show, then the screen is empty.
- [ ] **9. Cover for many songs:** select three songs of one album, *Edit details* > *Look up a cover for all*.
- [ ] **10. YouTube:** *Save songs*, choose a list, tap two videos; then open that list: both play.

### B. Two phones (about 15 minutes)
- [ ] **11. A guest joins:** scan the party's QR code with the second phone and reserve a song: it is in the queue.
- [ ] **12. The host remote:** host panel > the remote button, scan it with the second phone: Pause, Skip and Clear work.
- [ ] **13. Put back the backup on the second phone:** copy the backup from check 1 there and restore it: playlists, Tube-oke lists and karaoke playlists are there. (Only if that phone holds nothing you want to keep as it is.)

### C. The second phone as the TV (about 20 minutes; no TV box needed)
On the second phone: menu > *Use this phone as a TV screen*, and hold it sideways. It runs the same screens as the TV box.
- [ ] **14. Connect:** cast from the main phone, type the four digits: the TV's Home shows.
- [ ] **15. Music on it:** title, cover, queue and lyrics: nothing is cut off at the edges.
- [ ] **16. A party on it:** reserve two songs: *Select a Song*, *Next up*, the words, the score, the next song.
- [ ] **17. Lock the main phone** for two minutes during a song, unlock, pause, play: it goes on. (The first time you connect, the phone asks about running when locked: choose *Continue*, then *Allow*.) If it still drops, press *Send log* on the TV right after.
- [ ] **18. Let the TV go** in the middle of a song: the song goes on from the main phone.
- [ ] **19. Tube-oke list on it:** a video starts, not only the YouTube logo.

### D. The Mi Box, when you can
- [ ] **20. Check 19 again on the Mi Box.** If only the logo shows, wait 20 seconds, note the message, press *Send log* on its Home. Also open the queue with the Air Supply songs: if it says *Artist*, *Send log* too.

Say "1 to 10 fine, 6 wrong: ..." and that is enough.

---

## Everything else

Everything below is covered by automated tests, but most of it has **never been used by hand**. Sections 1 to 13 were ticked on the phones; **sections 14 to 19 are what is left to try** (14 first). Tick each box when it behaves as written. If it doesn't, write what you saw next to it (a photo or screenshot helps) and send it over.

**Phones:** the Infinix X6873 (GT 30 Pro) and the X695. Both have the latest debug build. The X6873 has the most songs, so use it as the **Player** and the X695 as the **Controller** unless a step says otherwise. Both are currently named "My Phone": rename one in Settings > Device name (for example "GT30 Pro"), it makes the lists clearer.

Notation: **P** = on the Player phone, **C** = on the Controller phone, **W** = in a web browser.

---

## 1. Pairing and trust
- [x] **P** Start as PLAYER. The **Connect** tab shows a QR code.
- [x] **C** Start as CONTROLLER > **Scan QR code**. After scanning, **P** shows a pairing request. Tap **Accept**. **C** shows the dashboard.
- [x] **C** Press back to leave the Controller screen, then open **Start as CONTROLLER** again. It reconnects **by itself, with no code and no Accept**.
- [x] **P** Close the Player (back to home) and start it again. **C** reconnects with no code.
- [x] **C** Close the app completely (swipe away) and reopen > Controller. It reconnects with no code.
- [x] **C** Other ways to connect > **Nearby**: tap the Player in the list. It connects **with no code** (it is trusted).
- [x] **P** Rename the Player in Settings, restart it. **C** > Nearby > tap it. Still no code.
- [x] **P** Connect tab > **Forget** the Controller. **C** then needs the QR code again (and says so clearly).
- [x] Typing the 6-digit code still works as a fallback (after a Forget).

## 2. Screens
- [x] **P** Three tabs: **Player**, **Connect**, **Music**. The "who is connected" pill stays on top of all of them.
- [x] **C** Five tabs: Now Playing, Queue, Library, URL, **Online**. They scroll sideways if needed.
- [x] **C** On Queue, Library, URL and Online a small **mini bar** (title, previous, play/pause, next) sits under the tabs. Tapping its title goes to Now Playing.
- [x] Both phones stay in portrait when you rotate them.

## 3. Basic playback
- [x] **C** Library > tap a song. It plays on **P**, and **C**'s Now Playing shows title, artist and **album art**.
- [x] **C** Play / pause / next / previous work.
- [x] **C** **Progress bar:** tap a spot (say 70%). The thumb **goes straight there and stays**; it does not jump back to the old place first.
- [x] **C** **Volume slider:** same. Release at 40% and it stays at 40%.
- [x] **C** **Speed:** set 1.5x. The song audibly speeds up. Skip to the next song: it stays 1.5x. Set it back to Normal.
- [x] **C** **Sleep timer:** set 15 minutes, check the countdown shows. Cancel it. (Optional: set it and wait to see the Player pause.)
- [x] **P** The Android notification shows the song and its buttons work. Lock the screen: music keeps playing.

## 4. Library
- [x] **C** Search box filters by title, artist and album.
- [x] Chips: **Songs, Artists, Albums, Favorites, Recent, Playlists** all show something sensible.
- [x] Song rows show **album art** (a music note where a song has none). Scrolling a long list stays smooth.
- [x] **Heart** a song. It appears under **Favorites**. The heart also shows on Now Playing for the playing song.
- [x] **Recent** lists songs you just played, newest first.
- [x] **Playlists:** New playlist, add a song from its menu, open it, Play all, rename, remove a song, delete the playlist (songs stay in the library).
- [x] **Multi-select:** long-press a song, tap two more, **Add to playlist**. Then again with **Select all** > **Add to queue**.
- [x] Settings > **Song list > Text size** changes the song rows (Small is the default and the smallest).
- [x] The same library features work on **P**'s own Music tab.

## 5. Queue
- [x] Play a song, add two more with **Add to queue**. Now tap a **different single song** in the Songs list: it plays **now**, and the earlier queue is still there after it.
- [x] Tapping a song **inside an album or playlist** (or **Play all**) replaces the queue with that list.
- [x] Reorder by dragging, remove one, clear the queue.
- [x] **Restart test:** line up 4 songs, play the 2nd, then close the Player app completely and start it again. The same queue is there, **paused on the same song**. Play starts it.

## 6. Online Library (Jamendo)
The Controller build already has your Jamendo ID. If the tab asks for one, paste it.
- [x] **C** Online tab > search "piano". Results show **art, title, artist, album, length and licence**.
- [x] Try all four modes: **Keyword, Genre** (tap the "jazz" chip), **Artist** (type a name), **Album**.
- [x] Wait a few seconds between searches: results should come back every time. (Jamendo drops searches sent too fast; the app spaces them, so a search may take a moment.)
- [x] Tap **Play on Player**. After a few seconds of buffering **P** plays it, with the right title and artist.
- [x] **Seek** inside the Jamendo track works.
- [x] **Add to queue** on two other tracks. They join the end of the queue and don't interrupt.
- [x] Tap a **licence** (for example "CC BY-NC-ND 3.0"). The licence text and link appear.
- [x] **History** (clock button): the tracks you played are listed, newest first, with the time. **Play** an entry again. **Remove** one. Turn **Keep history** off, play something: it is not added. Turn it on again. **Clear** empties it after asking.
- [x] **Restart test:** queue two Jamendo tracks and one of your own, close and reopen the Player. All three are still in the queue, in order.
- [x] **No internet:** on **C**, turn on airplane mode (or Wi-Fi and data off) and search. You get "No internet connection…" with **Try again**. Your own Library still lists songs (reconnect Wi-Fi to the Player if needed).
- [x] Jamendo tracks you play do **not** appear under Favorites or Recent songs (they are history only).

## 7. Web Controller
First switch on GitHub Pages (repo Settings > Pages > Source: **GitHub Actions**) and wait for the workflow to finish. Then:
- [x] **W** Open https://dbsuarez.github.io/remote-tunes/ . It loads.
- [x] **P** is in **Auto** or **Online** mode and shows a room code. **W** Enter it, type a name, Connect. **P** shows the request. Accept. The web dashboard appears.
- [x] **W** Reload the page. It reconnects by itself ("Reconnecting to your Player…").
- [x] **W** Disconnect, reload: the **name you typed is still in the box**.
- [x] **W** The dashboard has the same tabs. Play a song from the Library; progress bar and volume don't snap back.
- [x] **W** Online tab: paste your Jamendo ID **once**, search, **Play on Player**. Artwork shows (or a music note).
- [x] **QR to web:** point the **stock camera app** (not RemoteTunes) at **P**'s QR code. It opens the web page, which connects by itself. Tap **Accept** on **P**.
- [x] **QR in the app** still works after that (scan it with **C**).
- [x] While **W** is connected, connect **C** by tapping its saved Player: it takes over, and **C** can reconnect later with one tap and no code.

## 8. Other apps (Phase 5, never run on a phone)
- [x] **P** Settings > External app control > turn on, read the explanation, grant Notification access.
- [x] Start Spotify or YouTube Music on **P**. **C** Now Playing > **Other music app**. Play/pause/next/seek work as far as that app allows. Switch back to RemoteTunes.

## 9. Odds and ends
- [x] Settings > **Diagnostics** opens, shows sensible numbers and **Copy** works.
- [x] Switch **C** to mobile data only, keep **P** on Wi-Fi, mode **Auto**: it should still connect via the online room (needs online mode on **P**).
- [x] Turn **C**'s screen off for a minute and back on: it reconnects.

## 10. Group play (the Controller plays along with the Player)
Put the two phones side by side, same Wi-Fi, music with a clear beat. **C** is connected to **P** locally (not via the internet).
- [x] **C** Now Playing > **Play on this phone too** > switch on. The status goes "Joining…", then "Getting the song from the Player…", then **"Playing in sync"**.
- [x] You hear the song from **both** phones, and it sounds like **one** song (no echo or flam). It may take a few seconds to settle after starting.
- [x] The card shows **Off by** a small number (ideally under 30 ms, shown in teal) and a connection delay of a few ms.
- [x] **Fine-tune:** if one phone is consistently ahead, move the slider (+ if **C** sounds late, - if early) until they line up by ear. Close the app and reopen it: the setting is remembered.
- [x] **P** pause and play: **C** pauses and resumes with it.
- [x] Drag the progress bar on **C** (a seek): both phones jump and stay together within a couple of seconds.
- [x] Next song: **C** keeps up (it fetched the next song ahead of time, so there should be no gap).
- [x] Play on **P** at 1.5x speed: both follow.
- [x] Walk the phones to different rooms, or put **C** in your pocket with the screen on: it stays in step. (Screen off or app in the background may stop it: tell me what happens.)
- [x] Switch the Wi-Fi off on **C**: the card shows reconnecting and **C** goes quiet. Switch it back on: it rejoins by itself.
- [x] Play a **Jamendo** track: **C** says it can't follow ("Waiting for the Player to play a song from its library"), the Player plays alone. Back to a library song: it rejoins the sound.
- [x] Switch it off: **C** goes silent. (It also deletes the temporary song files.)
- [x] **C** connected through the internet only (mobile data, Auto mode): the switch is disabled and says it needs the same Wi-Fi.
- [x] Note the **round-trip** and **clock spread** numbers and whether the sound ever drifts apart over a whole song. This is the most useful thing to report.

## 11. Group play hardening and Auto-align (new)
Same setup as section 10 (**P** = Player, **C** = the phone that plays along, side by side, same Wi-Fi).
- [x] **C** switches on **Play on this phone too**. The **screen stays on** by itself while it is on (it does not dim and lock). Switch it off: the screen behaves normally again.
- [x] While it is on, the card shows **"This phone's own audio delay"** with a number (some phones don't report it; then the line is missing).
- [x] Turn **P**'s music to a Bluetooth speaker or earbuds, or connect **C**'s to one: the card shows an **orange warning about Bluetooth**. Back to the phone speaker: the warning goes away.
- [x] Move **C** far from the Wi-Fi router: a warning about an **uneven Wi-Fi** may appear. Move back: it goes.
- [x] Let it play a whole song **without touching anything**. The **Off by** number should stay small and steady. Note its typical size, and how often you hear it correct itself (a hard jump is a click or skip; a speed nudge should not be audible).
- [x] Seek on **C**, pause/play, next: after each, **C** is back in step within a couple of seconds and **does not keep jumping around**.
- [x] **Auto-align** (the microphone button): put the phones about 10 cm apart, volumes up, quiet room. Tap it, read the box, **Start**. The Player plays a short series of clicks, first alone (about 5 s), then **this phone alone** (about 5 s). Keep quiet.
- [x] A permission box asks for the **microphone**: allow it.
- [x] A message tells you what it found, for example **"This phone was 37.0 ms late. Fine-tune set to +37 ms."** **Write down the number it reports and the phones' names.**
- [x] **Run Auto-align a second time.** It should now say it is **already lined up** (within a few ms). If it reports a big number again, tell me both numbers.
- [x] After Auto-align the **Player is back to what it was**: the same song, queue and volume (it was silenced for a few seconds in the middle).
- [x] While Auto-align runs, tap **Cancel**: it stops, and the Player's volume and queue are back to normal.
- [x] In a noisy room, or with the volume very low, Auto-align says it **could not hear the clicks** and changes nothing.
- [x] After Auto-align the song really **sounds together** now. If it doesn't, nudge it by ear and tell me how far off it still was, and which way (this tells me how accurate the measurement is on your phones).
- [x] Deny the microphone permission: Auto-align says so and changes nothing.

## 12. Smaller new things
Both phones now run the **release build** (faster than debug; same app).
- [x] The app opens quickly and your data is all still there (songs, playlists, trusted devices).
- [x] **Queue search:** Queue tab > the search button. Type part of a title, an artist or an album: the list narrows and says "N of M". Tap an entry to play it, tap the cross to remove it. Close the search: the whole queue is back and dragging works again.
- [x] **Carry on where it was:** play a song to about the middle, pause, close the app completely and open it as Player. The bar shows where it was. Press Play: it continues from there, not from the start. A different song chosen instead starts from its beginning.
- [x] Play a song, close the app **without pausing**, reopen: it is within about 10 seconds of where you left it.
- [x] **Settings > Diagnostics:** there are now sections for the saved queue, Online Library, and **Group play** (sound output, the phone's own audio delay, microphone permission). While playing along, it also shows the live "Off by", round trip and fine-tune numbers. **Copy** works, and the text contains no Jamendo ID.
- [x] Auto-align (section 11) works on the release build too. If it is **muted at the wrong time** (the Player goes quiet before the first clicks finish, or this phone never gets loud), tell me what you heard.

## 13. Feel and color (docs/handoff.md)
- [x] **Haptics:** on the Controller, Play/Pause gives a firmer tap; Previous/Next a light one; letting go of the volume or seek slider, hearts, long-press to select and picking a song give a small click. **Settings > Look and feel > Haptic feedback** off: all silent.
- [x] **Album-art colors:** play songs with different covers. The Controller's accent (progress bar, play button, highlights) fades to the cover's color in about half a second. Covers that are grey or missing keep the normal teal. The accent is never Spotify-green and stays readable on the dark background. **Colors from album art** off: always teal.
- [x] **Queue Peek:** on Now Playing a small sheet rests at the bottom showing the song playing. Drag it up: the next 3 songs appear, further up the whole queue. Tap a song: it plays. Drag down: it tucks away. The player controls above are never covered, and you can still scroll the page to its last card.
- [x] Nothing queued, or playing an internet track: no sheet is shown.

## 14. Start here: the new things most likely to behave differently on a phone
These were built after `v0.7.0` and have **never been tried on a phone**. Do them in this order (the riskiest first). Tick the box, or write what you saw next to it. (Settings is grouped now: where a step says "Settings > X", open the group that holds X, or type X in the Settings search box.)

- [x] **One-tap rescan:** first add your music folder once (Library > + > Add folder), then Settings > Library > *Music folders and rescan*: it is listed with its song count. Put a few new songs in it, then Library > + > **Rescan music folders** (or the button on that page): the report shows *Folders scanned* and *Added*. Create a **new subfolder** with songs and rescan: it asks *A new folder* (untick it: it is left out and not asked again). **Move** a song to another folder and rescan: *Moved*, it plays, keeps its playlists. **Delete** a song file and rescan: after the report *1 song not found*; *Keep them* leaves it, *Remove* takes it out. Switch off the SD card / rename the music folder and rescan: it says the folder could not be reached and does not call the songs missing.
- [x] **Queue gestures:** on the Queue tab swipe a song to the **left**: it goes, and a message offers **Undo** (tap it: the song is back in the same place). Swipe a song to the **right**: the playlists open; pick one; the song stays in the queue. Long-press a song: the bar shows *1 selected*; tap more songs; **Add selected to a playlist** and **Remove selected from the queue** both work; *Cancel* ends it. There is no cross or add-button on the rows any more.
- [x] **Tag cleanup:** Settings > Library > Tag cleanup. The counts look right for your library (audiobooks not counted). *Fill in from the file names*: the review shows only songs whose title is just the file name / artist unknown; tick a few, Apply with *Also write into the music files* on: the songs change in the library, and the message says how many files were changed (or that Android refused: then turn on All files access in Settings). *Undo* puts a batch back; apply two batches and undo the older one first to check it works. *Search online* (try it for a few minutes and press Stop): suggestions appear; *Select the sure ones* picks only the green-tick ones; apply a few and check the album and year on the songs. Genres appear as *genre: (empty) → Rock* lines. For a sure match whose album has no cover, *Also download covers* brings the picture when you apply (the message says how many). The *Covers* section runs the Album art finder for the rest. Carry on the search later: it does not ask about the same songs again.
- [x] **Audiobooks:** Library > + > *Add audiobook folder*, pick the folder with your books; add a second one from another place. Check: they do **not** appear in All Songs, Artists, Albums or shuffle; the Library has an **Audiobooks** category with one entry per book; open a book: chapters in order. Play a chapter for a minute, go to another app, come back (or close RemoteTunes) and play it again: it carries on where you stopped. Open the book and press *Play all*: it starts at the chapter you left. A music song never remembers its place. Add a new chapter file to a book folder, *Rescan audiobook folders*: it is added (and *Rescan music folders* does not touch it). Song menu > *Mark as audiobook* / *Mark as music* works. Settings > Audiobooks > switch off *Remember my place*: books start from the beginning again.
- [x] **Insights:** menu > Insights. Check the totals look right for your library, the genre and artist bars, the last 12 months and the most played / skipped lists. Open it with an empty library: it says there is nothing yet.
- [x] **Insights, tag cleanup and left-out genres:** Library tab: *Tag cleanup* shows a bar and *Updated / Needs review / No match* that agree with Settings > Library > Tag cleanup. The filter button (top right): Christian and Gospel are listed and no longer appear in the genre charts, top artists, most played or Listening; switch *Audiobooks* off or remove a genre and the numbers come back; what you set is kept after closing the app.
- [x] **Play history and Listening:** play a few songs (let one finish, skip one quickly, listen to one for a minute), then open Insights: *Listening* shows plays today, minutes, and the genre / artist lists. Settings > Library > *Clear play history* empties it; the switch above it stops new plays being noted.
- [x] **Play history in the backup:** Backup and restore: *Include play history* is on. Back up, restore on the other phone (or the same one): the report says *Plays added to the history*; Insights > Listening shows them. Restoring again adds nothing.
- [x] **Match by hand:** restore a backup where a few songs have another name here. In the report tap *Match by hand*, pick a song for each, *Apply*: the report shows them as *Matched by hand* and their playlists / hearts arrive.
- [ ] **Export copied songs:** if you ever used *Add songs*: Settings > Backup and restore > *Export N copied songs to a folder*, pick a folder: the songs appear there as *Artist - Title*.
- [x] **Rescan when the app opens:** Settings > Library > turn it on. Copy a new song into your music folder, close RemoteTunes completely and open it: a note says one new song was added. Add a whole new folder and reopen: the note points you to Rescan music folders instead.
- [x] **List options:** open All songs, tap the sliders button (top right). Try *Show titles only* and each *View as*; Grid: tap plays, long-press picks. Go back and open an album and a playlist: they keep their own look (still standard until you change them). Pinch a list with two fingers: apart = bigger (up to Grid), together = smaller (down to 1 line); one finger must still scroll normally. Close and reopen the app: the looks are remembered.
- [x] **Look up this song:** Edit info on a song with wrong details, tap *Look up this song*. Pick a match: the fields fill in, the cover shows, the lyrics preview shows. *Apply*, then *Save*: the song, its album's cover and its lyrics are updated. Try with no internet: it says so.
- [x] **Pictures on the controlling phone and the web page:** set a banner for a group and a background on the playing phone, then open Ambience from the other phone and from the browser: the banners and the background appear after a moment (a couple of seconds, longer on a slow connection). Change one on the playing phone: the new picture shows within a few seconds; remove it: it goes.
- [x] **Ambience in the web page (computer):** connect the web Controller to the Player, tap the leaf button in its top bar. The Player's sounds show; switch one on (it starts on the phone within a couple of seconds), move its volume and the master volume, try play/pause/stop, the timer and a mix. A change made on the phone shows up in the browser within a couple of seconds. There is no menu with Settings or file adding (those stay on the phone).
- [ ] **Cloud Library on the web page (computer):** in Cloudflare add the CORS rule from the Cloud Library settings (*Using it from the web page*). Open the web Controller (https://dbsuarez.github.io/remote-tunes/), tap the cloud button, the gear: enter the address and keys. The list loads. Tap the upload button, pick 2 or 3 songs: titles and artists start from the file names; use *Artist / Album / Genre for all*, *Upload*. They appear in the list and play on a connected Player. If the list will not load or the upload fails with a network error, the CORS rule is the first thing to check.
- [ ] **Cloud artists, albums, playlists (phone with the keys):** Library > Cloud Library: open the *Artists* and *Albums* tabs, open one, *Play all*, then the phone's Back button (it returns to the list, it does not leave). A song's menu > *Edit info*, change the artist, *Save*: it moves under the new artist. Menu > *Add to playlist* > *New playlist*; add a second song; *Playlists* tab: open it, play it, remove a song, rename it. On the other phone and the web page tap *Refresh*: the same playlist is there. A phone with only the address shows no edit or playlist buttons.
- [x] **Our own folder browser:** Library > + > *Add folder*: RemoteTunes' own screen opens (not Android's). Folders show how many songs and folders they hold, and songs show inside. Go into your music folder, *Add this folder*: *Choose what to add* appears as before. Check the SD card if you have one, the phone's Back button (goes up), *Add audiobook folder*, and a second add (it opens where you were). If a folder that has songs shows as empty or can't be read, say which phone and folder.
- [x] **Ambience, set-up:** menu > Ambience. White, pink and brown noise play at once. Tap *Rain*: pick the downloaded file; it plays. Do the others, and *Add a sound* for any extra. Long-press a sound to change or remove its file.
- [x] **Our browser everywhere:** *Add songs*: tick songs in two folders, *Add*. Backup: *Back up to a file* > choose *Download* > *Save here*; make a second one the same day (it gets a number). *Restore*: the browser asks for All files access if it is off; *Allow*, come back: the backup files show; restore one. *Export copied songs* and *choose the music folder* use the browser too. Cloud settings > *Import everything from a file* and *Change cover* the same. If a folder looks empty or saving is refused, say which phone and folder.
- [x] **Ambience, choosing a file:** tap a sound with no file, *Add a sound*, and *Choose another file*: each opens RemoteTunes' own browser; only MP3, OGG, WAV and FLAC files are listed; a tap on one uses it. Files copied to *Download* show up.
- [x] **Ambience, Import a folder:** copy your sound folder to the phone (not inside a music folder). Ambience > *Import a folder* > pick it: the list shows each file and where it goes. Change one, leave one out, *Import*: the slots fill and the others appear under *My sounds*. Import the same folder again: it says what it replaces and makes no doubles.
- [x] **Ambience, loudness (set the maximum volume again first: sounds are much louder now):** the quiet ones (crickets, campfire, rain on leaves) are clearly audible and about as loud as the noises; no harsh distortion on crackles. Hold one > louder or softer: it changes while playing. *Selected* shows just what is on.
- [x] **Ambience, the new look:** swipe the groups (each changes color), tap the title for the list, the house, the eye (what is on); words readable on every color; nothing cut off on the smaller phone. Mixes: the ones that can play are on top.
- [ ] **Picture thumbnails:** choosing a banner picture in a folder with many photos: thumbnails appear and scrolling stays smooth; the list button switches and is remembered; photos show the right way up.
- [ ] **Sorting:** sort All Songs, an album, a playlist and the folders; Play all follows the order; reopen the app: the order is remembered. Sort the queue with the setting on, then off. Also while controlling the other phone.
- [ ] **Cloud keys in a backup:** switch it on, give a password, restore on a fresh install with it (try a wrong one first); the Cloud Library works. Note how long the password takes on the phone.
- [ ] **Sound pictures:** the built-in sounds show the new pictures, clear both off and on; hold a sound and try each tab and *All* with a search; pick one and *Use default*; check that a picture you chose before the update is still there. Note any picture that doesn't suit its sound.
- [ ] **Freesound:** get a key and paste it; search from an empty sound; play a preview (the sounds and song keep playing); *Use* it, check it plays and loops; add a new one from the menu; check *Sound credits*; try with the internet off.
- [ ] **Pixabay and credits:** *Find on Pixabay* opens the browser on the right search; add the download; type a credit; take a backup and restore it.
- [ ] **Ready-made mixes:** heart button: descriptions read well on your screen; play a few, including the tone ones with headphones, and note any whose volumes need changing.
- [ ] **Search the sounds:** magnifier at the top; try a sound name and a group name; switch one on from the results; with the keyboard up the results are visible, and the play bar returns when it is hidden; X and Back return to the same page; try on the other phone too.
- [ ] **Sounds that are on:** switch on a few (icons, and a pale emoji such as a cloud or snowflake): all are clear and plainly on. Menu > Settings > *Sounds that are on*: try each choice; it is remembered.
- [ ] **All the pictures:** the chooser opens without a long wait; search for pictures you could not find before; scroll far down *More from Game-icons*; a chosen one still shows after reopening the app.
- [ ] **Sounds in a row:** pinch apart and together on the Ambience sounds (no accidental taps or page turns); try 2 and 5; close the app and see that it is remembered.
- [ ] **Insights:** both tabs; each period; touch bars (the numbers show and are readable); touch a song, a genre, an artist and *Never played* (it plays what it says). Note whether it opens quickly with your whole library.
- [ ] **Studio engine (Settings > Playback and sound, at the bottom):** switch it on, close the app fully (swipe it away) and open it again. Play a song from the library: it plays, pauses, seeks, the notification buttons and the next/previous work, the song ends and the next starts. Equalizer > Sound effects > Room sound: *Large hall* on a song with drums or a solo voice (best with headphones) should be clearly audible, *No room* plain again; *Bass boost* too. Equalizer page: switch it on and move a band or choose a preset (Bass boost, Vocal...): the sound changes while you drag (a very short break is possible when the first band is moved away from flat). Try the ten sliders, *Limit* and the compressor too. If the sound has an odd swishy colour, switch *Equalizer on the studio engine* off (Equalizer page, above Sound effects): it must go away, and the room sound and bass boost keep working. Check what is missing and says so: internet/cloud songs, crossfade, visualizer. A phone call or pulling the headphones pauses it. Switch it off, restart: back to the usual engine.
- [ ] **Room sound (Equalizer page, Sound effects):** choose *Small room*, *Large hall*, *Plate*: does the music sound as if in a room (some phones take it and change nothing, then say so to the owner so it can be marked as not working)? *No room* returns the plain sound; *Turn all off* clears it; kept after closing the app.
- [ ] **Measure songs without tags (Settings > Playback > Even out loudness):** with *By song* on, tap it. A card counts songs (about a second each) and has *Stop*. Afterwards loud songs without a tag are quieter, and tapping again says every song already has its loudness. A song that cannot be read is counted in *could not be read*. Audiobooks are not measured.
- [ ] **Ambience settings from the other phone and the web page:** menu > Settings on the Controller phone: *Loudest allowed* and *Bedtime schedule* change the playing phone (check on it), and *Volume steps* and the looks apply on this device.
- [ ] **Sound effects (Equalizer page, at the bottom):** Bass boost: at 0 the music sounds exactly as before; raise it and the low notes are stronger; a strong setting on a loud song, does it distort? Stereo width with headphones: the sound spreads wider (on the speaker it may do little). *Turn both off* and the sound is the same as at the start. A phone that lacks or refuses one says so beside its slider. Check that **the equalizer, the compressor and the 10 bands still sound the same** with the effects at 0, and that closing and reopening the app keeps the effects, applied when the music starts.
- [ ] **Equalizer after a cold start:** set a strong preset, close the app completely, open it and play: the sound must be changed at once, without opening the equalizer screen. Also after a crossfade.
- [ ] **Song under the sounds:** Ambience > Selected (eye button) > the Music tile while a sound plays: both are heard, also with the screen off; a call pauses both; *Stop* pauses both; try the two switches in menu > Settings > *Song and sounds*.
- [ ] **Restore on a fresh install:** back up, reinstall, restore: it offers to scan the folders; audiobooks come back as audiobooks; left-out folders stay out; the device name and online relay are as before; Diagnostics shows the right version.
- [ ] **Saved backups:** after a backup, *Saved backups* lists it; rename, delete one, restore one.
- [ ] **Small things:** pages fade; swipe on Now Playing (switch it on in Settings) without disturbing the progress bar; a long artist line scrolls; sleep timer stops at 2 hours; lyrics full screen shows the cover; Edit info shows the file path.
- [ ] **Night screen for music:** the brightness button on the cover, and the one in the sleep timer window: very dim, stays on, the song changes by itself, the buttons work after a tap, leaving restores the brightness. Also while controlling the other phone.
- [ ] **Now Playing layout:** the progress bar sits under play/pause, just above *Up next*; the cover is large; nothing needs scrolling on either phone, also with the visualizer under the cover, lyrics open, and a long two-line title. Controlling the other phone, *Play on this phone too* is below (scroll down).
- [ ] **Categories:** menu > Settings > *Categories and sounds*: make one, rename it, drag it up, add one of your sounds to it, move a built-in sound into it (the fireflies mark yours), select several sounds and move them together, drag the sounds, give it a banner, delete it. Close and reopen the app: the order stays.
- [ ] **Play once / Play alone:** with one of your long files, switch both on: starting it stops the others; it ends by itself and does not start again; pause and play carry on from the same spot; the time left counts down. Try with the screen off, and from the other phone.
- [ ] **Update check:** if *Check for updates* once met GitHub's limit (many checks within an hour), it should now still find the update and download it.
- [ ] **Sleep timer dial:** the moon button opens it; the knob turns smoothly both ways, one ring per hour; the button lights up with no time beside it; *Disable* works. Set 2 minutes with *Play last song to end*: the song finishes, the next waits paused (try with Crossfade on, and with the screen off). Then from the other phone.
- [ ] **Cover from the phone:** Edit info > *Choose a cover picture*, frame it, Save with *write into the music file* ticked: with *This song only* just that song changes; with *All in this folder* every song in the folder does; the message says how many files were written, the songs still play to the end, and another music app shows the cover. Try one album first. Try one MP3 and, if you have them, M4A and FLAC.
- [ ] **Skip silent endings:** play a song known to end in long silence: the next starts about a second after the sound stops (the first time it may take a moment to find out). A song with a quiet fade-out is not cut early. Try with Crossfade on, and with the switch off.
- [ ] **Home-screen shortcuts:** hold the app icon: *Ambience*, *Audio Books*, *Cloud Library* and *Online Library* appear. Try each with the app closed, and again with it open on another screen. Rename Ambience in Settings and check the shortcut's name.
- [ ] **Binaural Beats** (with stereo headphones): each ear hears a slightly different tone and a slow pulse; no click when it starts, stops or loops; pulling the headphones out pauses it; it mixes with rain; the sleep timer stops it.
- [ ] **Solfeggio and isochronic tones:** each starts and stops without a click and loops without a gap or tick (listen past a few 4-second rounds); the isochronic pulses sound even; Deep Sleep to High Focus differ.
- [ ] **Your own tone:** make one of each kind and wave, change one while it plays (it changes), a binaural one shows the headphones mark, delete one; restore an Ambience backup that has one. Note how long *Save and play* takes.
- [ ] **Import into a category:** import a folder, choose *Put new sounds in* > *New category*; all new sounds are there. Switch *Original volume* on for it: the sounds are quieter or louder as the files are, and change while playing. Try a very long file (30 minutes or more).
- [ ] **Ambience banner and menu:** swipe on the banner and on the title; the title is readable on your pictures; the group list as *Banners* looks right with your pictures; the three-dot menu holds banner picture, import, rescan and stop watching.
- [ ] **Ambience backup:** Settings > Backup and restore > *Back up Ambience* > Download. It reports a size; copy the file to the other phone, *Restore Ambience* (allow All files access if asked): sounds, mixes, pictures and banners appear and play. Time it with all your sounds, and say if the app stalls or closes.
- [ ] **Night mode:** the moon button: the screen goes nearly black and very dim, stays on; a tap shows pause, stop and leave; leaving gives back the usual brightness.
- [ ] **Bedtime schedule:** the alarm button: set it 3 minutes ahead, leave night mode on (charging): the mix starts by itself and stops after the chosen time. Then try once with the app only in the background and the screen off, and say whether it started.
- [ ] **Ambience banners:** the picture button beside a group name > choose a photo (allow All files access if asked) > drag, pinch, set the height, tick: it shows at the top of that group only, still after reopening the app. Try a very large photo and a tall one. *Move and zoom* again; *Take the picture away*.
- [ ] **Ambience name:** Settings > search "Ambience" > type your name, save: the menu, the screen title and the notification show it; clear it: *Ambience* is back.
- [ ] **Ambience, new files:** after importing your folder, put a file named like an empty button (for example "Whale.mp3") into it with a file manager, come back to Ambience: it says it was added and the button plays. A file with another name is ignored. Take a sound's file away, press the rescan icon: it stays empty.
- [ ] **Ambience, the long list:** swipe between the groups (dragging a volume slider must not turn the page) and tap the chips; *Ready* shows only sounds that play; each group shows all its places, each with a fitting picture (say any that shows as an empty box). Green, blue and gray noise play and sound different from each other. Sounds you added before are still there (Rain is now *Morning Rain*, Ocean Waves *Waves*, Stream *Brook*, Wind *Light Wind*). Import your folder again and check the matches.
- [ ] **Ambience, many at once:** switch on 12 sounds: no crackle, no sound dropping out, the phone stays responsive. Listen to each loop for a few minutes: is there a gap or click when it starts again? Say which file.
- [ ] **Ambience at night:** set the maximum volume, a 30 min timer, lock the phone: it keeps playing, fades over the last 5 minutes and stops. Notification: pause, play, stop. Leave it running with *No timer* overnight on the charger and off it: still playing in the morning? How much battery?
- [ ] **Ambience and the rest:** start music: ambience stops; start ambience: music pauses. A phone call pauses it and it comes back. Pull out headphones: it pauses. From the other phone: menu > Ambience, change sounds, volume, timer, a mix; the playing phone follows, and never goes above its maximum.
- [ ] **Cloud extras (needs a network that reaches the public address):** Songs tab > sort button: try each; play two songs, then *Recently played* lists them; reopen the app: the sort is remembered. *Select*: pick 3, *Queue*; pick 2, *Edit info*, change only the genre. A playlist > *Reorder*: drag with the handle, *Save*, check on the other phone. A song's menu > *Change cover*: pick a picture, for the album: every song of it shows it (also after reopening). The phone's Back button leaves selecting first.
- [ ] **Shuffle and Play all:** turn shuffle on, then *Play all* on a playlist, an album and a folder a few times: it starts on different songs. Tapping a song still plays that song. Shuffle off: it starts on the first. Try from the other phone, and *Play all* / *Add all* (with an empty queue) in the Cloud and Online Library.
- [ ] **Album art while playing:** play a song, then scroll All songs and a folder: no picture blinks, on this phone and when controlling the other one.
- [ ] **Songs without a cover (needs songs with no album tag):** after updating, open the app once, then browse their folder: a song with no picture in its file shows the default one, and one with its own picture shows its own.
- [ ] **Album art flashing:** scroll All songs quickly up and down, with songs that have covers and songs that do not: the ones without keep the default picture with no blink; covers fade in once and are there at once when you scroll back.
- [ ] **Cloud Library, the quick way:** copy `docs/cloudflare_r2.txt` to the phone (USB or Drive), Settings > Lyrics and online > Cloud Library > *Import everything from a file*, pick it: the fields fill in and it says the keys work (and which of the key sets it used).
- [ ] **Journeys (2026-12-04, first part):** Ambience > Journeys: four cards. *Play* on **Quick Spark** with headphones: a progress ring for a few seconds, then it plays; the card shows the stage, the progress bar, the beat rising from 6 to 12 Hz over the first minutes and the volume rising; no clicks while the beat changes (listen with headphones, binaural). Stop; *Play* again starts at once (kept). Switch the **Tone** to Isochronic: it is made again (a few seconds) and pulses; also on the speaker. **Build**: rain comes in during the Build stage and goes out at the end (needs the rain file). Pause and Stop work; the sleep timer fades it. Settings > Journeys > *Made journeys*: a list of each made one (name, tone, size, when played); tick one, *Delete 1*, confirm: only that one goes and the line in the settings updates; *All* ticks everything. Check the first Play of a 45-minute **Deep Dive** (how long it takes, and that the phone does not get hot).
- [ ] **Journeys made as they play:** Journeys > *Make it as it plays* on. *Play* **Deep Dive**: it starts at once (no ring), plays without gaps or dropouts for the first few minutes and while you use the phone for something else (the screen off too), and the card follows it. Pause and Resume keep the place; Stop ends it. Does the battery or the heat show over 10 minutes? Back to Off: a journey is made and kept as before.
- [ ] **Solfeggio journeys:** Journeys > Tone > *Solfeggio*, a frequency list appears (*Balance 528 Hz* first); *Play* **Quick Spark**: a steady tone, only its loudness rises and falls, the card says *Tone: 528 Hz (steady)*; pick another frequency and play again: it is made again and has that pitch.
- [ ] **SBG sessions:** copy the sample folder to the phone (it is in `Download/sbg` after `adb push`). Ambience > title > *SBG sessions* > **Import a folder** (small buttons while the list is empty; after that the same, *Import files* and *Delete all* are in the three dots at the top, and *Delete all* asks first) > choose the `sbg` folder (allow *All files access* if asked): a list says how many were imported; the groups (*Antianxiety, Sleep...*) open; search finds by name; **Play** a 30-minute one: it plays with no gaps, the row shows how much is left, **Stop** ends it; **Preview** plays a short version (about 90 seconds) of the whole arc; *About this file* shows the file's own text; start a second one: the first stops; the sleep timer fades it; **Delete** one and *Delete all*. The session that plays has a sound-wave marker and a bold name; its group (also when closed) has the marker and *playing now*, and the marker moves when another group's session starts. Each session has a picture (the same for a group at first): its menu > *Change the picture* changes it, the picture button beside a group's name changes the whole group; *About this file* opens a wide window with small type. Check the first minute of a session with a fast beat and loud level for volume: nothing should be uncomfortably loud at the usual volume.
- [ ] **Preview and the sound under a preset:** Journeys > *New journey* > pick *Focus*, tap **Preview**: a short version plays (about 90 seconds: the beat climbs quickly), the button says *Stop the preview*; tap it, or save, or go back: it stops. A preset card's menu > *Change the sound underneath* > choose another sound: the card says *(changed)* and plays with it; *Restore the usual* puts it back.
- [ ] **Journeys by feeling:** the Journeys page: *Sessions* (four cards), *By feeling* (eleven cards, each with its length, beat shape and picture), then *Yours* and *New journey*. Play *Warm* and *Focus*: they make and play like the others; the card menu changes a picture.
- [ ] **Start from a feeling:** Journeys > *New journey*: tap *Focus*, *Sleep*, *Warm*, *Energise*: the summary changes (for example *8 → 14 → 10 Hz*) and the name follows; type your own name then tap another feeling: your name stays; tap a stage: the beat sliders say *calm and relaxed* and so on; *Save* and *Play* one.
- [ ] **Music, A to Z and pictures for journeys:** New journey > *Under the tone*: the sounds are in alphabetical order, *Music (the song in the player)* is there when the player has a song. Choose Music, *Save*, *Play*: the song comes in quietly from silence, rises with the journey, and at the end (or *Stop*) the song stops and the player's volume is what it was. Card menu > *Change the picture* (also on the four that come with the app): the picture of the journey changes.
- [ ] **Your own journeys:** Journeys > *New journey*: change the name, the length and the sound underneath, tap *Peak* and raise its beat, *Save journey*: it is listed under *Yours*; *Play* makes it (a few seconds) and plays; *Edit* from the card's menu and *Save* again: if it was playing it stops; *Delete*. From the other phone and the web page the same page makes one and the playing phone plays it.
- [ ] **Cloud upload window and covers (2026-12-04):** upload 2 or 3 songs: the window keeps one size while the names change (like when music is added), and the screen does not lock during a long upload. Then play a Cloud Library song: Now Playing, the mini player and the lock-screen notification show its album cover (a song uploaded without a cover shows the plain one). Also from the other phone and the web page (the web page needs the CORS rule for pictures to show).
- [ ] **Cloud Library (set-up first, see the user guide):** Settings > Lyrics and online > Cloud Library: paste the public address, *Test the address* (it says how many songs, or that nothing is there yet). Paste the S3 API address into *Account id*, bucket and the two keys, *Test the keys* (it says the keys work). Library > long-press 2 or 3 songs of yours > the cloud-upload button: the review shows sizes; *Upload*. Then Library > **Cloud Library**: they are listed; tap one: it plays (streaming, a short wait). Search, a genre chip, *Play all*. Open the same Cloud Library on the other phone (it needs only the address): it lists and plays them too. Delete one from its menu: it goes from the list and the bucket. In the Cloudflare dashboard check `catalog.json` and `songs/` are there. If a song will not play, say which phone and the error.
- [ ] **Compact header, Grid menu, folder menu:** open an album: List options (sliders) > *Compact header*: the header's *Play all* becomes an icon. Set All songs to *Grid*: each cover has a small menu in its corner (Play next, Add to queue...). Library > Folders: each folder has a menu (Play / Add to queue / Add to playlist).
- [ ] **Leave out by name:** Settings > Library > Excluded from library > *Add a rule* `intro`: it offers to remove matching songs; add a folder or rescan with a file named like that: it is left out. Remove the rule: the file comes in on the next add.
- [ ] **Compressor (needs a quiet song and a loud one):** Equalizer > Compressor: Off, then Medium: loud parts should come down and quiet parts stay audible, with no crackle. Try with the equalizer off. If a phone refuses the effect, the 10-band view says so.
- [ ] **Audiobook folders in a backup:** back up, restore on the other phone: the report lists audiobook folders that are not at the same place (add them with *Add audiobook folder*).
- [ ] **Visualizer position:** with the visualizer on the cover, Settings > Visualizer shows *Position on the cover*: Bottom (the default) sits at the bottom of the picture; try Top and Middle.
- [ ] **Visualizer on the cover:** Settings > Visualizer on, then *Show it on the cover* on. Now Playing: the cover is dimmed with the bars over it; tap them to change the style. Open the lyrics: the bars go; close them: they return. Switch it off: the bars are under the cover again.
- [ ] **Visualizer button:** on Now Playing the row under the title has a new button (graphic equalizer icon) just to the **left of the volume button**. Tap it: the visualizer appears under the cover (the first time Android asks for the microphone permission); tap again: it goes. It matches the Settings switch. On your smallest phone check that all seven buttons fit.
- [ ] **Cover buttons:** on Now Playing the cover has *Add to a playlist* at the top left and the lyrics button at the top right. Show the lyrics: the top left becomes *Show fullscreen* (no overlap), the top right becomes the cover button; hide them again and the playlist button is back.
- [ ] **Edit info writes to the file by default:** Edit info on a song: the box *Also write into the music file* is already ticked. Save: the message says the file was changed (or that Android refused and it was saved in RemoteTunes only).
- [ ] **Backup, lyrics and album art only:** Backup and restore > *Choose lyrics and album art only* > *Back up to a file*; restore it on the other phone: only lyrics and covers arrive (no playlists, hearts or settings change).
- [ ] **Settings groups and search:** Settings now opens on a short list of groups. Open each: every setting you had is in one of them (Playback and sound, Library, Look, Lyrics and online, Other phones and connection, Updates and about; Backup and restore is its own row). Type "crossfade", "vibration" and "spotify" in the search box: the setting appears right there and can be changed. Tell me if you cannot find something where you expect it.
- [ ] **Moved songs:** move a few songs from one folder to another on the phone (your "proper folder"), then Library > + > Add folder on the music folder. The report shows *Moved (found again at the new place)*, nothing is added twice, the songs play again (no more "file missing") and keep their playlists, hearts and counts.
- [ ] **Backup and restore (do this when you move to the other phone):** On the old phone: Settings > *Backup and restore* > *Back up to a file*, save it somewhere (Downloads), copy it to the new phone. On the new phone: add your music folder first (Library > Add folder), then Settings > *Backup and restore* > *Choose a backup file*; it shows what is in it; tap *Choose* and pick your music folder (the one that holds the same Rock / Jazz... folders); *Restore*. The report says how many songs were found by place, by tags, and which were not found. Check: playlists are back with the songs in order, hearts are back, Most played / Most skipped show the counts, the skin and equalizer are as before, **album covers are on the albums that had none** (the switch shows how many covers and how big the file will be), and an Edit info change made on the old phone (after `v1.0.7`) shows on the new one. Restore it again: nothing is added twice.
- [ ] **Shuffle without repeats:** Shuffle on with 8 or more songs. Press Next many times: no song comes twice until all have played; then (with Repeat on) a new round starts and does not begin with the song that just ended. Pick a song from the queue: it does not come round again in that round. Back then Next goes to the same song.
- [ ] **Next crossfades:** Crossfade on (try 3 s), a song playing: press Next. The new song's name shows at once, the old song fades out under it. Press Next twice quickly: no song restarts twice. Paused: Next changes normally. Previous (after a few seconds into a song) fades back too.
- [ ] **Default pictures:** songs with no cover show the Remote Tunes picture (lists, Now Playing, mini player); Artists show the artist picture.
- [ ] **Visualizer tap:** on Now Playing tap the bars: it switches to the next style and names it for a moment; six styles (no ring); it is remembered after closing the app.
- [ ] **Add to playlist:** try it from an artist row's menu, an album row's menu, inside an album (header button), a search result, a queue row, the folder tree, and the button on the cover. Inside a playlist: pick several songs and remove them with the new button.
- [ ] **Counts:** the Library list shows a number on each category; Most played and Most skipped show "12 plays" / "3 skips" in bold on each row. Queue rows show the album.
- [ ] **Crossfade:** Settings > Crossfade, set 5 s. Play an album from the phone: near the end of each song it fades out while the next fades in. **The first change after opening the app fades once and the next song does not start over** (this was a bug in `v0.12.0`, fixed in `v0.12.1`). Skipping and pausing during a fade behave. Off gives normal gapless.
- [ ] **Version:** Menu (top of the list) says *Version x.y.z*; Settings > App updates starts with *RemoteTunes x.y.z* and the build number; Settings > Diagnostics > Version shows the same. When a newer version is out, a card appears at the top of the app and the Menu says *A new version is available* (the app checks by itself about once a day).
- [ ] **Song change bug (crossfade / gapless):** if the next song starts early and then restarts from its beginning, do this right after it happens: Settings > Diagnostics > Copy, and send it. The *Playback log* at the bottom says what the player did (fade started, next song loaded, song ended, moved on). Also say whether Crossfade is on and how many seconds.
- [ ] **Write tags into files:** Edit info on a song > *Also write into the music file*. Tick it and save: the message says whether the file was changed. If Android refuses it says *Saved in RemoteTunes only*; then Settings > *All files access* opens Android's page for the app: switch it on, come back (the row shows Allowed) and save again. Report which phone and which folder if it still refuses.
- [ ] **Visualizer:** Settings > Visualizer on; allow the microphone permission. Under the cover bars move with the music, stop when paused, keep moving after a song change and during a crossfade. If you refuse the permission, it says so. Report if the bars stay flat on any phone or output (speaker / Bluetooth).
- [ ] **Visualizer styles (new look):** Settings > Visualizer on; four style chips appear (Bars, Mirror, Circle, Wave). Try each while a song plays: the movement should be smooth (not jumpy), the bass bars should not sit at the top all the time and the treble bars should move too; quiet and loud songs both fill it; when you pause it falls away smoothly. Tell me which style you like best and what still looks wrong.
- [ ] **Leave folders out:** add a folder that has subfolders: *Choose what to add* appears. Untick one, add: the report shows Added and Left out counts. Add the same folder again: the unticked one stays out. Settings > *Excluded from library* lists it; the undo arrow lets it back in. With a folder already added, untick one and tick *Also remove their songs*: the report shows Removed. Remove one song from the library, add its folder again: it does not return.
- [ ] **Leave single songs out:** in *Choose what to add*, the arrow beside a folder (and *its own songs* at the top) lists its songs; untick one and add: the report counts it as left out, and adding the folder again leaves it out.
- [ ] **Top this week by genre and refresh:** Online Library home: under the three shelves, genre chips and a shelf *Popular this week · pop*; pick *jazz*: the shelf changes to jazz. Leave the tab open for 20 minutes (or come back to the app after a while): the shelves fetch again without a pull down.
- [ ] **Audiobook progress, speed, backup:** play a few minutes of a chapter and leave: its row shows a thin bar and a percent, the book in the Audiobooks list shows *N chapters · P%*. Change the speed while the book plays, play a song, then the book again: the book has its speed, the song its own. Back up and restore on the other phone (add the audiobook folders first): the books come back marked, with their place. Backup and restore > *Find songs I edited before*: it says how many songs it flagged.
- [ ] **Online Library home:** Online Library tab (your Jamendo ID entered): with nothing searched, three shelves of covers appear (Popular this week / this month, Newest releases) one after another (a few seconds), and genre chips. Tap a cover: it plays on the Player; press and hold: it queues; *Play all* plays the first and queues the rest. Pull down to refresh. In airplane mode: the usual no-internet message and *Try again*. Settings > *Suggestions in the Online Library* off: the tab is blank until you search.
- [ ] **Report:** adding files or a folder ends with a report (found, added, already in the library, left out, removed, skipped with reasons). The progress card keeps the same size while file names change, and the screen does not lock while it runs.
- [ ] **Lock screen:** start a song, lock the phone: the player (title, cover, buttons, a heart for library songs) shows on the lock screen. If it does not, tell me what you see (nothing at all, or a notification without buttons). The GT 30 Pro did not show it earlier (probably a phone setting).

## 15. Sound
- [ ] **Gapless:** queue two songs that flow into each other (an album or a live recording), crossfade off. Let the first end: the second starts with no gap or click. Skip, repeat-one, shuffle and removing the next song still work.
- [ ] **Equalizer:** the equalizer icon in the top bar (or Menu > Equalizer). Play a song first. Bass boost: the bass is clearly stronger; switch it off: normal again. *Remember for ...*, change the output (headphones / Bluetooth) and back: the settings follow the output.
- [ ] **EQ extras:** the curve moves with the sliders; Preamp changes the overall loudness; Bass / Treble (Tone) and Limit work (Limit turns the music down when you boost).
- [ ] **10-band EQ:** on the EQ screen switch to *10 bands*. Ten sliders (31 to 16k) with a note about the phone's real bands. Bass sliders change the sound as you expect; a preset fills all ten; switching back works; it is still there after closing the app.
- [ ] **True 10-band EQ (new, riskiest of the sound items):** EQ screen > *10 bands*, switch the Equalizer on, then pick a preset or move a slider. The note under the switch should say **"Ten real filters"**. If it says *blended onto them*, this phone refused real filters: tell me the phone and Android version. With real filters: raise only the 31 Hz slider, you should hear **only the deepest bass** change (the old blended view moved a wider part); raise only 16k and only the highest treble changes. Turn *Limit* on, boost two sliders by +10: loud music should not crackle. Play two songs with crossfade on: the EQ still applies to both, with no jump at the change. Switch back to the phone's bands: it still works. Turn the visualizer on at the same time: bars still move.
- [ ] **Even out loudness:** Settings > Update tags from files, then Even out loudness > By song. Songs from albums with Replay Gain tags are turned down to about the same level (untagged songs are unchanged).

## 16. Now Playing and the menu
- [ ] **Music player first:** the app opens on Now Playing for this phone's songs (bottom bar Now Playing / Library / Search / Queue, chip *This phone* on top). Switch tabs: the mini player shows under every tab but Now Playing. With nothing playing there is **no** RemoteTunes notification.
- [ ] **Now Playing:** the cover is big (never more than about 40% of the screen), the title is in the accent color; favorite / shuffle / repeat / speed / sleep timer / volume (a speaker button with a small vertical slider) sit under it; the 10-second buttons jump; the format line ("44.1 kHz · 320 kbps · MP3") shows for local songs. On your smallest phone nothing is cut off.
- [ ] **Queue sheet:** only a thin handle rests at the bottom; tap it or swipe it up (middle, then full); a swipe in from the right edge does the same. **Tapping the player above the raised sheet puts it away.** Tapping a row jumps to it.
- [ ] **Queue tab:** opening it scrolls to the song playing. Settings > *Queue opens at the song playing* off keeps the list where it was.
- [ ] **Lyrics:** the button in the cover's top-right corner fades the cover out, then the lyrics card fades in at the cover's size; the line being sung is big and bright, the rest dimmer, fading at the top and bottom; tap a line to jump; *Show fullscreen* opens the big view; the button brings the cover back. A song with no lyrics says so; offline says it can't reach the service; Settings > Lyrics from the internet off says they are switched off. Timed lyrics also come from Megalobiz when LRCLIB has none (credited on the card).
- [ ] **Menu** (top-left button): Now Playing, Lyrics (shows them on Now Playing), Library, Playlists, Search, Queue, Equalizer, Skins, Remote playback, Settings, What's new, Help. A swipe in from the left edge still opens the Library, not the menu.
- [ ] **Skins:** Menu > Skins lists 7 looks; tapping one changes the colors at once and it is remembered. Add (+) accepts pasted JSON (copy one to see the format), explains mistakes; an added skin can be removed.

## 17. Library and search
- [ ] **Library list:** the Library tab opens on a list of categories (All Songs, Folders, Folder tree, Albums, Artists, Album Artists, Composers, Genres, Years, Favorites, Recent, Top, New, Playlists); each opens with a back arrow to the list.
- [ ] **Most played / Most skipped / Never played:** Library > *Most skipped*: play a song and press Next within 10 seconds a few times; it appears with "1 skip", "2 skips"... Let a song play for a minute and press Next: no skip is added. *Most played* shows "3 plays"-style counts. *Never played* lists songs you have not started. Settings > *Reset play and skip counts* clears them. (Counts begin from zero with this version.)
- [ ] **Genres / Years / Album Artists / Composers:** Settings > Update tags from files, then those lists fill in.
- [ ] **Folder tree:** starts at the top of your music folders; tap folders to go in, the up arrow to come back (the folder you left is tinted); songs in a folder play from the one you tap.
- [ ] **Folders:** long-press a folder, tap more, add them to a playlist or the queue; open a folder far down the list, press Back: same spot, that folder tinted.
- [ ] **Search:** the search button opens it. Songs, albums, artists, album artists and folders in sections; *See all* narrows; recent searches show when the box is empty and survive closing the app. **Select** (or a long-press) picks several songs for the queue or a playlist; Play / Shuffle work on the results.
- [ ] **Edit info:** a song's menu > Edit info; change the title, Save: the list shows it.
- [ ] **Album art finder:** Settings > Find missing album art says how many albums lack a cover, finds some; they show on the next song played from those albums.
- [ ] **Shuffle and repeat:** switch both on, close the app completely, open it: both are still on.

## 18. The other phone (remote playback)
- [ ] **Start remote playback:** the chip > Start remote playback; the pairing / QR page opens; the notification stays while nothing plays. On the other phone: chip > Control another phone > pick it. That phone's music shows in the same tabs and the buttons control it. Stop remote playback on the first phone: the other phone shows it disconnected and falls back to its own music.
- [ ] **Empty lists:** the resting-bars animation shows (with the words) on an empty Queue, Favorites, Playlists, a search with no matches, the Cloud Library pages, Online history, an empty folder in the folder view and an empty Ambience category; it is calm, not distracting, and still with *remove animations* on.
- [ ] **Selected page and swiping:** Selected with nothing on shows the resting-bars animation (and none of it moves when *remove animations* is on); switch on two sounds and the song: the song and the sounds are separate groups with a line between (no group names), the clear button (right, above the sounds) switches all the sounds off, leaving the song, and the empty animation is in the exact middle of the room left (also on your smallest phone); swipe between groups slowly and quickly: the banner fades into the next one (and its height changes smoothly with your own banners), no snap; the hint about holding a sound is gone.
- [ ] **The new look on Ambience:** a sound that is on glows softly and a tile shrinks while pressed; the fireflies brighten when a sound starts and dim when everything is stopped (still visible); swiping between groups fades the page colour and the top bar together, slowly but not sluggish; the group name is on a frosted pill over the banner/background; the mix list shows a strip of small pictures for each mix. With the phone's *remove animations* on, all of these are instant and still look right.
- [ ] **Ambience settings window and volume steps:** Ambience > menu > *Settings*: the groups *Volume, Song and sounds, Bedtime, How it looks, Your sounds* are easy to tell apart, each line says what it is set to now, and the search box finds a setting by a word you would use (*snap*, *grid*, *timer*, *firefly*). Change a few and come back: the lines show the new values. Settings that show their result on the page (*Background picture*, *Import a folder*, *Categories and sounds*...) close the window. The menu keeps only *Settings* and *Banner picture of this page*. **Volume steps:** a sound's slider, the song's and the master slider stop at 5, 10, 15... from the start; *Volume steps* has *Smooth, 1%, 5%, 10%*, and the choice is kept after closing the app and also moves the other sliders.
- [ ] **Background picture:** Ambience shows **Dusk** behind every page from the start; menu > Settings > *Background picture*: the ready-made ones (Dusk, Glow), *Choose a picture* and *Plain colours, no picture* (kept after closing the app); the crop screen is tall like the page, drag and zoom before the tick; the picture shows behind every page and the sounds stay readable; the slider changes the colour over it as you slide; *Move and zoom* works again; taking your picture away brings Dusk back; it comes back after a restore on the other phone. The group title has no arrow, and tapping it still opens the list.
- [ ] **Fireflies:** Ambience > a sound you added: two small yellow fireflies drift at the lower right of its picture, glowing brighter and dimmer; the app's own sounds have none. Menu > Settings > *Fireflies on my sounds*: size and brightness change as you slide, the switch hides them, and they are kept after closing the app. Many own sounds on one page: still smooth, battery not noticeably worse.
- [ ] **Open with:** in Files (or another app) tap an mp3, m4a or flac and pick RemoteTunes: it plays at once, with title and cover, both when RemoteTunes was closed and when it was open (also while controlling the other phone: it switches to this phone). It is not in the Library afterwards. An odd file shows "That file couldn't be played".
- [ ] **Pairing request** pops up over whatever screen is open on the Player.
- [ ] **Now Playing is the same** on both phones: cover, accent title, quick row, 10-second jumps, lyrics, queue sheet, edge swipes.
- [ ] **When the app opens** (Settings): *Control my last Player* reconnects by itself (chip says Controlling ...); *Start remote playback when the app opens* starts it at once.

## 19. Updates
- [x] **Updates:** Settings > App updates > Check for updates says "newest version" or offers the new one. Android asks to allow installs from RemoteTunes once, downloads, shows its install screen; afterwards your songs, playlists and trusted devices are still there.
- [ ] **What's new** (Menu) lists the release notes from GitHub.
- [ ] **Help > The full guide:** the quick start is on top, then the guide's sections (tap to open). Type "crossfade" in the search box: only the matching sections show, already open. Clear it and the quick start returns. It works with no internet.

## 20. Karaoke (not tried on a phone yet)
- [ ] **Menu > Karaoke** opens. *Choose the folder* (the one with the `.kar`/`.mid` files, e.g. your MidiClef songs): the songs are listed, the search box finds by name.
- [ ] **Tap a song:** it says *Loading the sounds…* the first time (a few seconds), then plays through the phone speaker with the words on the screen. The music player (if it was playing) paused.
- [ ] **The words:** the line being sung is large, the words turn the accent colour as they are sung, the line before and after are dim. Try one `.kar` and one `.mid` file (some files have the words in a different way). Say which songs show wrong or no words.
- [ ] **Turn the phone sideways:** the big layout with the controls along the bottom; turn back: the smaller one. Leaving the screen puts the app back upright. The screen stays on while a song is open.
- [ ] **Controls:** back/forward 10 s, play/pause, stop, the position bar (drag), **Speed** (0.5 to 2: slower and faster, same pitch; tap the number to reset), **Key** (-6 to +6: there may be a very short gap while it changes; tap the number to reset).
- [ ] **Sounds:** the piano button: *MuseScore General* downloads (a progress bar), then choose it and open a song: does it sound fuller? Delete it again. *A file of your own* with an `.sf2` you have. Does the *Sounds* choice survive closing the app?
- [ ] **Other things still work** after using Karaoke: the music player, Ambience, a journey (the sound libraries share some files, so check that Ambience still plays after you have opened a song).
- [ ] Tell me: any song that will not open or is out of time with its words, and whether the sound is as good as MidiClef.
- [ ] **Karaoke volume:** the Volume slider under the words. Is a song as loud as the music player at the usual level (the middle)? At the top, does it distort?
- [ ] **Karaoke playlists:** in the song list, the ⋮ of a song > *Add to a playlist* > *New playlist…*; add a few songs; the *Playlists* tab shows it; open it: *Play* plays the songs one after the other (the next starts about a second and a half after one ends); *previous/next song* buttons; *Shuffle*; drag the handles; ✕ takes a song out; rename and delete (it asks first).
- [ ] **Karaoke background:** the Background button on the full screen: *Two lines at the bottom* (only a band behind the lines is dark; with a video behind, can you watch it?), the *How dark* slider, and *Fit and move the picture…* for a picture or video of yours: pinch, drag, Fill the screen, Show it whole, Reset. Is it kept next time?
- [ ] **Smooth lyrics:** on the karaoke screen, the full screen and the sideways player, the words scroll up as they are sung; the line just sung stays above the one being sung. The full-screen lyrics of Now Playing (the button on the lyrics card) too.
- [ ] If **a song cannot be played after karaoke** (*Something went wrong*), open Settings > Diagnostics, copy the lines under the playback memory and send them to me: the real error is kept there now.
- [ ] **MuseScore download** (piano button > Download): it should now come through (a progress bar, then it is chosen). Before, the phone said *handshake error*.
- [ ] **Full screen** (button at the top of a song): only the words. Tap: a bar (close, songs, background, play, speed, key). Swipe from the right edge: the list of songs; tap one: it plays. *Background*: moving colours, dark, Dusk, Glow, *My picture*, *My video* (pick an .mp4): are the words readable over the video? Does the *How dark* slider help? Does the video keep playing quietly while the song plays, and does the song's sound stay normal?

## 21. Sideways Now Playing (not tried on a phone yet)
- [ ] On **Now Playing** (a song playing), turn the phone on its side: after a moment the sideways player opens by itself (cover on the left, controls on the right). Stand it up: it closes. Try with auto-rotate off in the phone's quick settings too.
- [ ] On another tab (Library), turn the phone: nothing opens.
- [ ] The button with the turning arrow on the cover opens it with the phone upright; *Back to upright* (the arrow in the row of buttons) closes it.
- [ ] The **lyrics button** puts the lyrics in place of the cover: they follow the song; *full screen* (the bar's first button) fills the screen; *Queue* shows the queue and a tap plays that song; back returns. Try a song with timed lyrics and one without (it should say the times are rough).
- [ ] Favorite, shuffle, repeat, volume, seek bar, previous/next all work. It also works when you control the other phone.
- [ ] Settings > *Sideways Now Playing* off: turning the phone does nothing, the button still opens it.

---

## 22. Web studio (the web page, in a wide browser window; not tried with the real Cloud Library yet)
- [ ] Open the web page in a window at least 960 px wide. Connected to a Player: three panels (library, songs, now playing) and the bar along the bottom. Drag the handles between the panels; reload the page: the widths are remembered. The button at the top right hides and shows the right panel.
- [ ] The switch at the top: **Control phone** shows the Player's library and controls it. **Play here** reads your Cloud Library (set the public address first: *Set up the Cloud Library*) and plays the songs in the browser: click a song, seek, change the volume, shuffle, repeat, next, previous. Does the sound start, and does it keep playing when you switch to another tab?
- [ ] The lyrics preview follows the line being sung (when LRCLIB has the song).
- [ ] Search at the top finds songs; the home button goes back to all songs. Playlists, Artists and Albums on the left open their songs.
- [ ] **The web page opens on its own player** (Play here) the first time; the switch at the top changes it and the choice is kept.
- [ ] **Full-screen lyrics:** the lyrics button in the bar along the bottom (or the full-screen button on the Lyrics tab): only the words over a background; a tap shows play, previous, next, the queue, the background and the way out.
- [ ] **Upload songs** (the cloud arrow at the top, when your keys are saved in this browser): pick songs from the computer, edit their details, upload; they appear in the lists afterwards.
- [ ] **Editing a cloud song** (phone: Cloud Library > the song's menu > Edit info; web: the ⋮ of a song or of the song playing > *Edit details and cover…*): change the title, then *Change cover…*, pick a JPG or PNG, tick *Also for the other songs of this album* if you want, Save. Do the lists and the cover update (on the other phone too after a refresh)?
- [ ] **Offline files** (the *Online / Offline files* switch at the top of the web player, no cloud needed): *Open a folder* (Artist/Album/songs works best) or *Pick songs*: they show in the three panels and play; *Add a folder* adds more; *Online* goes back to the cloud. Files are forgotten when the page closes.
- [ ] **Background frame** (full-screen lyrics > bar > Background > *Fit and move*, with a picture or a video): the whole picture or video with a frame in the shape of the screen; drag it, pinch, drag a corner; the darkened part is what is cut off; Preview shows the result with the words. Do it upright and sideways: each can have its own (the *Upright and sideways have their own* switch in the same window).
- [ ] **Tap to jump off** (the hand button in the bar): a tap on the lyrics then shows the bar; a long press shows it either way. **Long lines** wrap fully. The **video** keeps playing when you switch between the small and the full-screen lyrics.
- [ ] **Upright lyrics keep the old view** (album art and title); Settings > Lyrics and online > *New full-screen lyrics when upright* switches the new one on for upright too.
- [ ] **Studio engine:** Settings > Crossfade now works with it (also Next); let songs end on their own for a while: each next one must start. If one does not, Settings > Diagnostics right after.
- [ ] **New full-screen lyrics** (Now Playing, the full-screen button on the lyrics): the karaoke-style screen with the background; double-tap a line to jump (single tap shows the bar; the bar's hand button: single tap / off); the background window's picture/video buttons are there and the player's background is separate from karaoke's (upright and sideways each); turn the phone while the full-screen lyrics are open: it follows both ways; two-lines layout; songs with untimed words show a note. Settings > Lyrics and online > *New full-screen lyrics* off: the old view returns. Compare the two.
- [ ] **Karaoke on a TV** (docs/26): on the TV (or a second phone: Karaoke > ⋮ is not needed; install the preview on it) open RemoteTunes: the waiting page with four digits. On the phone: Karaoke, play a song, the cast button, choose the TV, type the digits. The sound moves to the TV from the same second; words very large on the TV. The remote: an arrow brings the bar; OK on play/pause, 10 s, next/previous song (they change the song on the phone), slower/faster, key down/up (the phone's sliders follow); the media keys work with the bar hidden; Back hides the bar, Back again returns the TV to the waiting page and the phone plays here again. Turn the TV off while it plays: the phone says so and plays here again. The second time the digits are not asked.
- [ ] **New TV screens (1.0.86):** on the TV after a cast starts: the now-playing screen in the colours of your skin (change the skin on the phone, cast again: the TV follows); buttons work with the remote; *Lyrics*, *Queue* (OK on a song plays it, Back closes the card), *Dark mode*. With nothing playing: the home screen with rows (Tube-oke lists, playlists, recent); pick a playlist (plays) and a Tube-oke list (the TV plays the video; a key press shows the bar; Stop returns). *Search*: type with the TV's keyboard, then *Type on the phone*. Nothing is cut off at the edges and there is no "From localhost" line. Karaoke keeps working, and pause then play carries on where it was. The full-screen lyrics of Now Playing keep the screen on. On the phone: Tube-oke > ⋮ > *Play a list on the TV* (with a TV linked).
- [ ] **Music on the TV:** Now Playing, the cast button (by the volume): choose the TV, digits once. The song plays on the TV (cover, title, artist, time), the phone is silent; pause, seek, next, shuffle on the phone follow on the TV; the TV remote's play/pause, next, previous and 10 s ask the phone; tap the cast button again (or turn the TV off): the music is on the phone's speaker again. Check that the TV does not start a second or two late after a seek, and that a song change on the TV is quick.
- [ ] **Edit title and artist** (karaoke list, ⋮): change them, open the song: the new title shows at the start. Try a .kar and a .mid.
- [ ] **Web: Shuffle play** begins with different songs each time.
- [ ] **Clicking another song while one plays** switches to it (it used to stay on the first).
- [ ] If the covers do not show for the cloud songs, the bucket's CORS settings need the page's address (the same setting the web upload needs).
- [ ] Make the window narrower than 960 px: the old narrow page comes back.

---

## 23. Version 1.0.80 (not tried on a phone yet)
- [ ] **Usual engine, equalizer on:** songs load and play, crossfade fades once; the equalizer and bass boost are heard.
- [ ] **Studio engine:** move a bass and a treble slider: both are heard, without a watery sound. Visualizer bars move. An online song plays after a short wait.
- [ ] **TV:** cast music from the phone (it used to say it could not). On the TV's waiting page, reach the update button with the remote.
- [ ] **Karaoke:** lock the phone while a song plays: it pauses. Switch *Karaoke keeps playing when locked* on and try again.
- [ ] **Song menu:** search for a song, ⋮ > Edit info, save; the new title shows in the queue and on Now Playing. Now Playing > ⋮ > Edit info and Playback speed.
- [ ] **Queues** open at the song playing: Queue tab, the other phone's Queue tab, the queue over full-screen lyrics (upright and sideways), the web page.
- [ ] **Web:** playlist covers on the left; the four-cover picture; Cloud keys from a text file.
- [ ] **Now Playing:** the row has five buttons; everything else is in ⋮. Set a sleep timer: a moon button appears; disable it: it goes. Cast to a TV: a cast button appears.
- [ ] **Play on a computer:** menu > Play on a computer > Start; open the address on a computer, type the digits; play, seek, next. Lock the phone and leave it five minutes: it must go on. Stop on the phone: the computer says the phone does not answer.
- [ ] **Where should the music play?** (phone's page) type the digits: the question shows. Try each: *On the phone* (page only steers), *in-sync* (sound on the computer; buttons on both; lock the phone; close the tab: the phone pauses), *standalone* with Phone, Cloud and files. In-sync > *On the phone*: the music carries on the phone.
- [ ] **In-sync holds its place:** crossfade on, press **Next** a few times: the computer starts each song once, without jumping back. If it ever keeps jumping back or the phone's time stands still, copy Settings > Diagnostics.

- [ ] **Where should the music play? (phone):** the icon at the top lists This phone, A computer, A TV, Another phone, and the switch. With a computer playing in-sync, tap *This phone*: the sound comes back to the phone, still playing, and the web page becomes the remote. With a TV: the icon turns into a TV; *This phone* brings it back.
- [ ] **TV survives a break** (second phone as the TV screen, both on this version): cast a song, lock the phone for two minutes: still playing; unlock, pause, play: carries on. Turn the phone's Wi-Fi off for about 10 s and on: the TV shows *Looking for the phone…* and then it is steerable again. Off for over 6 min: the TV goes to its waiting page.
- [ ] **Same on github.io** (after a push): connect by room code, **Playing on** icon > in-sync, then *Open the player*. Then ⋮ > *Back to the web page*.
- [ ] **Web crossfade, in-sync** (phone's Crossfade on, 3 s or more, listen on the computer): press Next and Previous: one song fades into the other. Let a song end: the same, and the new song does not start over or jump a moment later. Near the end of a song, pause on the phone, or seek back: the computer follows the phone.
- [ ] **Web crossfade, standalone:** ⋮ > *Crossfade* > 5 seconds. Press Next, and let a song end. Pause in the middle of a fade: silence at once. *Off*: songs change as before.
- [ ] **Go online:** type the phone's address yourself, ⋮ > *Go to the online page*.
- [ ] **Compact list (web):** the songs show one line each. Click *Compact* above the list > *List*: covers come back. Reload the page: the choice stays. Make the window narrow: the columns that do not fit are left out.
- [ ] **Tube-oke:** menu > *Tube-oke* (the name is a setting). Paste a video link, then a public playlist link: both play, Next and Previous work. Key button: add a key, search, tap a result. *Dim*: the screen goes dark and taps do nothing; hold to unlock. Press the power button: it pauses. Try the player's gear button for quality. Now Playing: seek, 10 s jumps, shuffle, repeat one and all, volume, speed, sleep timer, and the queue from the bottom (tap a song). Shuffle and repeat are as you left them next time. With saved lists, the button above the video switches between them. YouTube site (the top of the screen): search, tap a video: it opens in the player; the back button goes back a page; tap a playlist or channel: *Save as list* and *Play* appear. Player: *Add* > *New list…* or a list. Menu > *My lists*: open one, take a song out, drag to reorder, rename, delete. Menu > *Search with my key instead* switches. Menu at the top > *Export lists* to Download, send the file to the other phone, *Import lists* there: both lists appear and play. Turn the phone sideways: full screen; stand it up: back. Leave the screen and open it again: what was on starts again. A build made on this computer also shows saved lists (*Dante's List*, *cha0s' World*): both play.
- [ ] **Covers on the computer:** albums that were blank there now show.
- [ ] **TV with the phone locked** (the old problem): link, lock the phone, wait, then pause and play.

## 24. Version 1.0.88 to 1.0.92: Party mode, TV Karaoke, song packs (not tried on a phone yet)
- [ ] **Party stage:** the countdown 3-2-1 shows before a song (off in the party settings); the top line rotates *number – title – artist* of the song playing and the reserved ones, a long line goes along and comes back; the title and artist show in the middle as a song starts, then fade.
- [ ] **BGV:** with a time set, the video changes only at the next song; with the stage idle it rotates by itself.
- [ ] **Two-line words:** odd lines stay on the top row, even lines on the bottom row; only the line just sung is replaced, nothing scrolls.
- [ ] **Score sound:** a sound plays while the score shows (first file of `RemoteTunes/Score`); Karaoke settings > *Score sound*: pick another (listen with ▶), pick *None*; it is kept next time.
- [ ] **Guest page** (second phone, scan the code; port in the party settings): reserve a song: the button changes at once, a message shows at the bottom, the *songs waiting X of Y* line is in view without scrolling.
- [ ] **Songs search:** a ✕ appears in the search box once you type, and clears it.
- [ ] **Song packs:** the main pack lists 59,869 songs; a small pack (`name.rtidx` + `name.rtpack`) in `RemoteTunes/MyPacks` joins it after a rescan; a number that is taken is left out and the screen says how many.
- [ ] **Karaoke from the TV remote:** Karaoke tab on the TV: search, pick a song, reserve; it sings on the TV with the phone's songs; the waiting list shows on the TV; Back leaves the song.
- [ ] **Videos on the TV:** with *Background videos on the TV* on, a video plays behind the words (streamed from the phone; with *Send the videos to the TV* on, the first time takes longer, then it needs no Wi-Fi).
- [ ] **Connect to my phone** (from the TV's waiting page, a TV that was paired before): the phone asks and links.
- [ ] **Pause on a karaoke song** (phone, and on the TV): it carries on from the same place, not from the start. Lock the phone while it is linked to a TV: the link survives or comes back (6 min on the TV, up to 5 min on the phone).

## 25. Version 1.0.93 to 1.0.94: party night extras (not tried on a phone yet)
- [ ] **Stop (keypad):** while a song plays with another reserved, Stop ends it (no score) and the next starts; with none waiting the select screen comes back.
- [ ] **Leaderboard:** after a few scored songs, host panel > Singers > *Leaderboard*; *End Session* shows *Tonight's scores* first.
- [ ] **Guest page:** ↑ ↓ on your own waiting songs; ☆ favourites and the *★ Favourites* tab; the *Songbook* tab (A–Z, title/artist, pages); *Something wrong with this song?* sends a report.
- [ ] **Reports:** host panel flag while a song plays; Karaoke settings > *Reported songs* lists them (and Clear).
- [ ] **TV party screens:** host panel > TV button, pick the TV: songs sing there; while idle the TV shows *Select a Song* and the table; after a song the score card counts up with confetti. The same button brings the sound back to the phone.
- [ ] **Open with:** in a file manager tap a `.kar` or `.mid`: RemoteTunes opens and sings it.
- [ ] **Lyrics:** a line stays 1.5 s after the next starts (BGV button > Background sheet to change); effects (*How the lines come in*); the stage opens on a different background video each time.

## 26. Version 1.0.95: announcements, cheers, keys, set lists (not tried on a phone yet)
- [ ] **Next up:** each song starts with *Next up: singer, song* for three seconds, then the 3-2-1. Party settings > *Say it aloud*: the phone's voice says it (check the phone's text-to-speech is set up).
- [ ] **Cheer:** put a sound in `RemoteTunes/Applause`; a score of 80+ is cheered after the count-up; Karaoke settings > *Cheer sound* picks, listens, or turns it off.
- [ ] **Key and speed:** change a song's key, stop, sing it again: it starts in that key (*Per song*). Switch to *Per singer* and check another song by the same singer.
- [ ] **Host remote:** host panel > the remote button: a QR code. Scan it with a second phone (same Wi-Fi): it shows what is singing and the queue; Pause/Play, Skip to next, Next, ↑, ✕, Clear, add a song by search, the leaderboard. A guest's page (the invite QR) cannot do any of that.
- [ ] **Set lists:** make a playlist in the song list; host panel > playlist button: tap it, its songs join the queue; *Save the queue* makes a new one.

---

## 27. Version 1.0.96: score delay, lyrics font (not tried on a phone yet)

- [ ] **Score delay:** Party settings > *Score shows after* 3 s: the score appears 3 seconds after the last words; *Stop* during the wait shows it at once. 0 shows it immediately.
- [ ] **Lyrics font:** the Proxima Nova and PapaYo files are in `RemoteTunes/Fonts`. Karaoke settings > *Lyrics font*: both are listed in their own letters; pick one, the stage lyrics change. The *Background* sheet on the stage has the same choice. *Original* brings back the phone's font.

---

## 28. Version 1.0.97: TV and party fixes (not tried on a phone yet)

- [ ] **Mi Box, Tube-oke:** update the Mi Box **and** the phone. On the TV's Home open a Tube-oke list: it plays. If not, wait 20 seconds and note the message at the top.
- [ ] **Home first:** pause the music on the phone, connect the TV: Home shows. Press play on the phone: Now Playing shows.
- [ ] **Covers:** a song with no cover shows our own cover on the TV (big and in the queue).
- [ ] **Queue titles:** play *Air Supply* on the TV and open the queue: do the rows still say "Air Supply / Artist"?
- [ ] **Party on the TV:** play music on the TV, then open Karaoke on the phone (party): the TV shows *Select a Song* by itself. Reserve two songs: *Next up*, the countdown, then the words in **two large rows**, with the phone's background video. At the end the score, then the next song. End the party: the TV shows Home.
- [ ] **Party, TV's remote:** Next, Slower / Faster and Key work during a song.
- [ ] **Karaoke tab on the TV:** a song from there also shows two rows. *Whole song on the TV* (Karaoke settings) brings the scrolling words back.
- [ ] **Edited title:** edit the title of the song playing on the TV (or run Tag cleanup): the new one shows on the TV.
- [ ] **Party, TV mid-song:** sing on the phone, connect the TV during the song, press Stop: it goes quiet. Sing on the TV and press the TV button again: the song goes on from the phone.
- [ ] **Party, leaving:** connect the TV, sing nothing, end the party: the TV is free again.
- [ ] **Send log:** right after something goes wrong, press *Send log* on the TV's Home: it says *Saved on the phone*. The file is in `RemoteTunes/Logs` on the phone.
- [ ] **Open with:** a PDF or photo no longer offers RemoteTunes; an `.mp3`, a `.mid` and a `.kar` still do.

---

## 29. Version 1.0.98 (not tried on a phone yet)

- [ ] **Cover for many:** select three songs of an album, *Edit details* > *Look up a cover for all*: choose one, all three have it; their titles do not change.
- [ ] **YouTube, save songs:** on the YouTube site page press *Save songs*, choose a list and tap two videos: they are in the list and nothing plays. Press it again: a tap plays as before.
- [ ] **YouTube, small player:** the add button puts the playing video in a list.
- [ ] **YouTube, Karaoke button:** search a song with it on: karaoke versions come up.
- [ ] **Party, all of it again:** its inside was rearranged. Sing three songs with the TV, use Stop, key, speed, the score and *End session*.

## 30. Version 1.0.99 (not tried on a phone yet)

- [ ] **Backup:** the new backup brings back Tube-oke lists, karaoke playlists, party settings, and the genre and year you typed.
- [ ] **TV, large letters:** with the TV's own large text setting on, nothing is cut off or overlapping.
- [ ] **TV, words and buttons:** during karaoke show the button bar: the words move up above it.
- [ ] **TV, lyrics and queue:** opening one closes the other.
- [ ] **Ambience backup:** restored on another phone: imported SBG sessions, your own journeys and the journey tone are there.

---

## How to report
For each failure send: the **step number**, **which phone**, what you expected, what happened, and a screenshot if you can. For anything that looks like a crash, tell me roughly when it happened so I can read the phone's log.
