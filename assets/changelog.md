# What's new

Each version has its own heading, `## version — a short title`, and a list of what changed, in plain words. The app shows this
list in the menu under *What's new* (so nobody has to open GitHub to read it), and the release on GitHub uses the same text.

## 1.0.168 — The TV's own party changes its background video again

- **Fixed: at the TV's own party the background video did not change** from song to song when **Background on the TV** was off on the TV: that switch is for a phone sending its video to a TV, but the TV's own party obeyed it too and showed only its saved background (changed only by a restart). The TV's own party now always shows the video it picks, and the switch (with *Send them to the TV*) is no longer in the TV's settings.

## 1.0.167 — Even loudness for MP3s, and the Library measured as it plays

- **Even loudness for MP3s too:** Karaoke's **Even loudness** switch (on) now also brings a loud MP3 down to the usual level, so the sound does not jump between a karaoke song and an MP3. A Library song uses the loudness the Library already has (from its tag or from *Measure songs without tags*); any other MP3 is measured once while it waits in the queue and kept, so it is not measured again. A quiet MP3 is never turned up.
- **The Library measured as it plays:** with **Settings › Playback and sound › Even out loudness** on, a song that has no loudness yet (no Replay Gain tag, not measured) is measured in the background the first time it plays, and is evened out from the next time, so there is no need to measure the whole Library first. A party uses the same measurements.
- **An MP3 moves between the phone and the TV:** if the TV goes away in the middle of an MP3, the phone plays it on from where it was (it was taken for a YouTube video before), and when the TV is taken in the middle of one, it goes on there; the TV also lets the MP3 and its words go when the phone leaves.

## 1.0.166 — Guests can join at once, and an MP3 with no words shows its name

- **Guests can join as soon as the party opens:** the phone's guests' page is ready the moment the party opens, as on the TV and on a karaoke machine; there is no need to tap Invite first (Invite still shows the code and the address). A new switch in Party settings, **Guests can join as soon as the party opens**, is on; turned off, the page waits for Invite as before.
- **An MP3 with no words shows its name:** the song's title card (its name, who sings it, where it plays from) stays in the middle of the stage and the TV for the whole song, instead of an empty screen; the line at the top then only says what comes next.
- **Now playing for an MP3** no longer says *YouTube* before its name.

## 1.0.165 — Where each MP3 plays from

- **A mark beside each MP3** on the guests' page (the MP3s tab, the queue, Now playing) and on the stage as it starts: a **TV** when the TV has its own copy (it plays it itself), a **phone** when it is a file of the host's phone (sent to the TV over Wi-Fi when there is one), a **note** for a song of the host's Library. A line under the search says what each mark means.
- **How many, in pages:** the MP3s tab says how many there are (*130 MP3s*), and how many a search found (*4 of 130 MP3s*). They show 50 a page, by title, with **‹ Back** and **Next ›** buttons and *Page 2 of 3* under the list.

## 1.0.164 — Karaoke opens quicker, the party's words are yours, and MP3s at the party

- **MP3s at the party:** the guests' page has a fourth tab, **MP3s** (only when there are some): every MP3 by title, or found by a word of the song or the singer, with Reserve. An MP3 plays in its turn with the party's background and its timed words (no timed words: only the background), and none of the karaoke things: no score, no countdown, no timer, no melody, and not counted as sung.
- **Where they come from:** RemoteTunes/MP3s and the folders in it, on a phone, a tablet or the TV; on a phone or tablet the Library's songs too. *Get songs and extras* has *MP3s for the party* (not ticked at first: they are big), from the internet or a phone nearby, and so has *Copy to the TV*. The words are looked up once and kept; a .lrc of the same name beside an MP3 is used first.
- **With the TV:** it plays its own copy when it has the same file (the same name and size, from the internet or copied); otherwise the phone sends it as it plays.
- **Party texts:** Party settings > *Party texts* has every word the party shows and says (*Sung by*, *Select a Song*, *GET READY*, the six score words and their lines, the recap, the stage's messages, what is said aloud), each in a box to change, with a button back to the built-in text. *Save* and the party uses them at once; no new version needed. A box left empty keeps the built-in text.
- They are kept in RemoteTunes/Texts/party_texts.txt, which can also be changed by hand. *Texts* goes with the other extras: shared nearby, copied to the TV, and got from the internet (put the file in the MEGA folder's Texts).
- **Karaoke opens on MIDI** (the karaoke songs), not All. The songs show at once; the Tube-oke videos and the Library's MP3s are read after them, so they no longer slow the songs down.
- **All** mixes the lists without stopping the screen, and the Library's songs are kept while the app runs: read again only when the Library changed.
- Party settings > *Videos and MP3s in the song list*: off, the Karaoke list has only the karaoke songs (no Videos, MP3 or All), and it opens quicker still.

## 1.0.163 — The TV gets its songs from the internet

- **On the TV:** the start page has *Get songs from the internet*, and so has the party's Menu. The same list by kind with sizes (videos not ticked) and *Get them*, big for the room and the remote; no phone needed. What came is sung at once, also in a party going on.
- **New songs online:** when the TV starts it looks once; if there is something new, the start page's button says so (*New songs are online: 12 files, 40 MB*), and in a party a note says where to get them. Nothing comes without *Get them*. *Look for new songs when the TV starts* (on the TV's Get screen) turns it off.
- A TV with no songs says to get them from the internet, or from a phone.
- A phone on a cable network is not asked about mobile data.

## 1.0.162 — The songs online, nothing to paste

- **The instrumental timer** goes when the countdown dots come (it stayed on beside them), as it does for the 3-2-1.
- **Its new look:** the ring is in the words' colour with a black edge, like the dots, and its number is white with a black edge, like the party's other numbers; no dark disc behind it. Karaoke settings > *How the timer looks*: **Stage** (new, the usual) or **Classic** (the cyan ring, as before). The TV shows the one chosen.
- **From the internet:** the app knows where its songs and extras are online. *Get songs and extras* > *Check for updates* lists them at once, with nothing to paste; the next times it gets only what is new or changed. *Use another link* still takes a different MEGA folder link (and *Back to the app's own link* returns).

## 1.0.161 — Get songs and extras from the internet

- **From the internet:** *Get songs and extras* has a second way for family and friends far away. Copy the link you were sent (a MEGA folder link), then *Paste the link*: the same list by kind with sizes follows (videos not ticked), and *Get them* fetches them with the progress card and Stop. The link is kept on the phone: later, *Check for updates* gets only what was added or replaced in the folder. *Forget the link* takes it away.
- Not on Wi-Fi, it asks first and says how much mobile data it uses. When MEGA's free download limit is reached, it stops and says so; what came is kept, and the next try goes on from there.
- Songs that are already here (copied from a phone nearby, or by hand) are not fetched again.
- **No songs yet:** the empty Karaoke screen's first button is now *Get songs and extras* (nearby or from the internet).

## 1.0.160 — Share songs with a phone nearby

- **Share songs and extras:** Karaoke ⋮ > *Share songs and extras* shows a QR code. On the other phone, *Get songs and extras* > *Scan the QR*: it shows what it can get, by kind (Songs, Sound fonts, Background videos…) with the size of each, ticks all but the videos, and *Get them* copies them. Both phones on the same Wi-Fi, or the other on this phone's hotspot. Later, the same steps get only what is new or changed. A copy that stops goes on from there next time; it checks the room first and keeps the screen on. Logs, party photos and songbooks are never shared.
- **No songs yet:** the empty Karaoke screen's first button is *Get songs and extras from a phone nearby*.
- **Copy to the TV** also sees a file that changed but kept its size (a new song list of a pack), with a TV of this version.

## 1.0.159 — The words like a karaoke machine

- **The words at a party:** the rows are empty while only the music plays, the next lines come in about 4 seconds before they are sung (the first lines of the song too), and the rows go empty when the song's last line is sung, like a karaoke machine. Any break of 6 seconds or more counts. Karaoke settings > Lyrics > *Words after a music break*: *Just before they are sung* (new) or *At once* (as before).
- **Countdown:** four dots above the words count down to the first lines and after a break, going out one by one. *How it counts*: **Dots** (new, the usual) or **3-2-1** (the big numbers, as before).
- **The title card:** as a song starts, its number, title, artist and who sings it show in the middle while the intro plays, now on the TV too (it showed only for a moment there).
- **The score:** the digits spin and stop one by one, the last at the end, as on a karaoke machine. *How the score shows*: **Rolling digits** (new, the usual) or **Count up** (from 00, as before). *How long the score takes* has **With the drum roll** (new, the usual): the digits spin until the drum roll's crash and the score stands on it, as on a karaoke machine. Quick, Slow and Slower are still there.
- **Party sounds, built in:** the app has its own drum roll under the spinning digits and a sound after the score for each level, as on a karaoke machine: **100** a perfect-score sound, **90 to 99** a fanfare, **70 to 89** applause, **60 to 69** a clap, **under 60** a try again. Nothing to download or put in a folder. Karaoke settings > **Party sounds** has the six, each with *Listen*: *Built-in*, *Your own file* (picked from anywhere on the phone; a copy is kept in RemoteTunes/Sounds under the sound's name) or *None*. With your own drum roll the app finds its crash once and keeps it. The TV plays them too.
- **The sound files tidied, by themselves:** at the first start, the old RemoteTunes/Score and RemoteTunes/Applause folders go. Files that are the app's built-in sounds are deleted; any other sound is yours and moves to RemoteTunes/Sounds, and each sound keeps playing what it played. A note says what was done.
- **Updating:** What's new says the app closes while it installs. Then it opens again by itself (where Android lets it) and says *Updated to …*.
- **The score on the TV:** the number counts up and the confetti falls their whole time, also on a TV box that stops drawing for a moment as the song ends (it showed the count already done and the confetti for a blink). The TV's log says how long it stopped.
- **TV sound:** a TV that never changed its sound settings now plays the suggested ones (1024 × 4, Steady, 48000): they stopped the crackle on the Mi Box. *As before* is still there.
- **The TV** keeps how long a break is while the words are sung (it forgot it, so its break card could come late).
- **Setlists moved:** the karaoke ones are in Karaoke's menu (top right) > *Setlists*: **Karaoke Night**, and new **Warm Up** (songs sung at your parties before), **Slow Songs** (ballads, from their tempo) and **Not Sung Yet**. *Party* puts the list in the queue. The music ones are in Playlists > **Make a list for me**: Warm Up, Chill Session and New to You. The side menu has no Setlists any more.
- **Duets and Birit setlists** (Karaoke > Setlists), found by the app itself: **Duets** from two singers in the artist (not bands), "Duet" in the title, or the parts marked in the words (M:, F:, Both:); **Birit** from each song's melody: how high, how wide and how long it holds the high notes, the hardest of your songs, from moderate to the hardest. Each song is looked at once and kept (again only when its file changes). Hold a song in the list for *Not a duet* / *Not birit*; a song's menu in the songs list has *Put in Duets* and *Put in Birit*.
- **The app's own letters:** the app brings its own Roboto, so a tablet or a phone whose maker put in another font looks the same.
- **Control another phone:** connects by itself only when one Player is saved; with a phone and a tablet saved you pick. While it connects there is *Cancel*, and every other Player can be picked at once.

## 1.0.158 — Hold Melody to choose

- **Guests' keypad:** hold *Melody* for a row with Off, 25, 50, 75 and 100%; tap one to set it at once (a tap on Melody still makes it one step louder). The level now is filled in; a tap anywhere else closes the row.

## 1.0.157 — The TV's sound sizes really work

- **TV sound settings:** *Sound buffer* and *Buffers ahead* now really change how much music the TV keeps ready. Before, Android's sound way that the app used never read them, so only the sound path, the quality and the notes at once did anything. A size now plays through the app's own way to Android's sound, with exactly that room.
- *Sound buffer* has **Auto** (Android picks, how it always was); a setting that does nothing with the others says *not used*. The suggested values are now 1024 × 4 on Steady at 48000.
- **The words** wait exactly as long as the music is really late: with the suggested values of 1.0.154 they came about a quarter of a second late.
- **Updating the TV:** if Android's install screen does not open, or closes without installing, the TV says so (and where the file is to install it by hand), and each step of the install is kept in the log you save from the party menu.

## 1.0.156 — The sample shows how the lines come in

- **Karaoke settings > Lyrics:** the moving sample of the words now shows the choice made under *How the lines come in* (Slide in, Drop, Grow…) as soon as it is picked, and *How long a line stays* and *How dark behind the words* too. It always showed Rise and fade before; the songs themselves were right.
- The same in *Fit and move the picture*: its sample uses the effect chosen.

## 1.0.155 — A list of things to try

- **To try:** a list of what is new and not tried yet on the phones and the TV, each with what to do and what should happen. Turn it on in Settings > *Show "To try"*: it is in the menu with how many are left. On the TV: the party menu's *To try*, then *Show the list* (after that it is also on the TV's start page).
- Each one can be marked **Works**, **Doesn't work** (with what happened) or **Skip**, kept on that phone or TV; marked ones go to *Done*. **Copy results** on a phone gives the marks as text; a TV puts them in the log saved from its party menu.

## 1.0.154 — Sound settings for a TV that crackles

- **Sound settings on the TV:** the TV's party menu has *Sound settings (crackle?)*, and the host's page a **TV sound** tab (on the TV's own party). Five settings, each with what it does and what to try: *Sound buffer*, *Buffers ahead*, *Notes at once*, *Sound quality* and *Sound path* (Fast, Steady, Saving or Old). On the remote, OK or Right picks the next choice and Left the one before.
- **Try it:** a busy part (piano, strings, bass and drums) plays on the TV at once, to hear whether it still crackles. **Suggested values** sets the safer ones (2048, 8, 48, 48000, Steady); **As before** goes back to how 1.0.153 played.
- A change is used at once, or from the next song when one is on. Bigger buffers bring the music a little later; the words on the TV wait for it, so they stay together. Phones are unchanged.

## 1.0.153 — The guests' numbers on the screen, every digit said, and the melody at 50%

- **A guest's number on the screen:** what a guest types on their phone's keypad shows on the party screen and the TV, with their name (*Dante is choosing*), as it is said aloud. Deleting or clearing a digit there clears it here; it goes once they reserve, or after a few seconds without a key. The host's own typing comes first.
- **Every digit said:** typed fast, the numbers were cut off or lost. Now each is said to its end, in order; a typist far ahead skips the oldest, so the voice is never seconds behind.
- **The melody at 50%:** the MELODY key turns the melody off and on, and on is **50%**. Party settings > *Melody when on*: 25%, 50%, 75%, 100%, or *Steps* (each press one step louder, as before). Songs that start with the melody, and singers who want it, get that level too.
- **A slower score:** the number counts up in 4 seconds (*Score counts up*: Quick, Slow or Slower), and the confetti falls for 6 seconds at first. The card stays until the number is there.
- **Lists for the TV's own party:** *Give to the host* is back on the guests' page when the TV hosts alone. The list waits on the host's page (*Lists given to you*): **Add to the queue** puts its songs in the queue, sung by the guest who gave it, or **No, thanks**. On a phone's party the host's page can keep it as a playlist.
- **The end of the TV's party:** once its recap is closed (Back) or counted down, the app closes, for the TV's home screen at once. The host's page > *Close the app when the party is over*: off goes back to the start screen. Leaving from the party menu still goes to the start screen.

## 1.0.152 — What's new before an update, and a calmer small window

- **What's new before an update:** tapping **Update** (in Settings, on the Home card, or on the TV) first shows what changed in every version since yours, newest on top, with **Download and install** under the list. On the TV the remote starts on Download; Up and Down scroll the list. Tapped again after a cancelled install, it goes straight to the install.
- **Always the newest:** the app looks on GitHub again just before it downloads. An update found earlier that has since been replaced by a newer one is no longer installed first.
- **The party's top line lines up:** the R and its number, the song's line and the melody note sit on the same middle line as the round buttons, not higher.
- **The small window shows only the song:** the background, the words and the countdown, nothing else (no top line, no keypad, no buttons). It keeps the full screen's look, only smaller, so the countdown is no longer huge.
- **Back from the small window:** a tap on it brings the full screen back, also on phones where Android's own controls on it stop showing. The party screen no longer stays without its buttons, or opens the keypad inside the small window.

## 1.0.151 — Quieter marks on the party screen

- **The melody note fits the screen now:** the note in the top right is drawn like the words, white with a dark outline and a little see-through, and it fades in and out. It still shows only while a song plays with its guide melody on, on the phone and on the TV.
- **Songs reserved:** the top line of the party screen shows a pink **R** and the number of songs waiting, in the same outlined letters as the words, and nothing when no song waits. The TV shows it too, at the start of its *Next:* line. Like the blue box better? Party settings > *Songs reserved* > **Blue box** brings it back on the phone.
- **Next and Then on the party screen** name a song reserved from a folder by its name (and number), not by the whole path of the file.

## 1.0.150 — Updates you can find, back to the top, and the words before a break

- **Updates are kept in RemoteTunes/updates:** the downloaded update is saved there as *RemoteTunes-1.0.150-armeabi-v7a.apk* (the version and the kind of chip). When Android does not install it, open that same file with a file manager to install it by hand, with no new download. Once the new version runs, the old file is deleted.
- **Why an update did not install:** the app now hears back from Android and says why, for example *not enough space*, or *it clashes with the RemoteTunes on this device*, with Android's own words. On a TV the reason is also kept in the TV's log. Cancelled, the Install button works again.
- **Back to the top:** on the guests' and the host's pages, a round ↑ button shows once a long list was scrolled down more than a screen (the queue, the songs, the songbook, the photos, the settings…). One tap and the page is back at the top.
- **The words before a break in the singing:** with a short *Break seconds* (under 9), a line sung after the break showed before it, went away under the break card, then came back. Now it waits for the break, on the phone and on the TV.
- **A note when the melody is on:** a small yellow note in the top right corner of the party screen and the TV while a song plays with its guide melody on. Nothing shows when the melody is off.
- **Songs reserved from a folder** show by their name (and their number, when the file has one) on the guests' and the host's pages and on the TV's *Coming up*, not by the whole path of the file.

## 1.0.149 — A fixed host address with a passkey, the singer's key and speed, and fixes from the last party

- **The host's page has one address now:** open `http://<the TV's or phone's address>:<port>/host` on your second phone and keep it. The first time, it asks for the **host passkey** (six digits, **000000** at first); that phone keeps it, so after that the page opens by itself, also when the party restarts with a new code. Change the passkey on the host's page under **Settings** (it reminds you while it is still 000000). The QR code in the host panel and the TV's menu is that same address, so a guest who sees it still needs the passkey. Five wrong passkeys in a row: no more tries for a minute.
- **The singer's key and speed:** while a guest sings, their keypad shows **Key − / +** and **Speed − / +** for their own song: up to 4 half steps higher or lower, and up to 15% faster or slower. The TV shows the change for a moment ("Key +2", "Speed 95%"), also when the host or the remote changes it. Party settings (and the host's page) > *Singers can change the key and speed*. The change is remembered as the *Remember the key* setting says.
- **Singing without the melody was ignored:** a guest who chose *Sing my songs with the melody: off* still got the melody when their song started at once. It is kept now.
- **The end of the party:** the recap on the TV says "[party name] is closing in …" and counts down; **Back** closes it at once. Other keys do nothing meanwhile.
- **Typing on a guest's keypad** says the numbers aloud when no song plays, as the remote does.
- **Quiet first notes:** the song now waits until "Next up…" has been said, so it does not start under the voice (Android turns music down while it speaks).
- **Even out the loudness (MIDI songs):** songs written much louder than most are turned down to the usual loudness. Karaoke settings > *Even out the loudness* (on at first).
- **The song playing is marked** in the music player's lists: playlists, folders, albums and search.
- **Smoother sound on slower TV boxes** (like a Mi Box) when many instruments play at once.
- **The score screen** no longer says "auto score" under the score.

## 1.0.148 — The party's small window has the right shape

- **The small window of a party:** it could come out tall, with the stage squeezed into its top and black below, when the party opened while the phone was still upright for a moment. The window now always has the stage's own shape, and follows it when the screen turns.

## 1.0.147 — A small window, four rows of words, Videos and MP3 in the search, and the party photos

- **A small window when you leave the app:** while a karaoke song or a party plays, press Home and it keeps going in a small window over your other apps (the party video does not start again). The party screen and the karaoke player have a button for it too. Party settings > *Small window when you leave the app*: **When I press Home**, **Only with the button**, or **Off**.
- **Four rows of words:** Karaoke settings > *Rows of words*: **2** (as before) or **4**, so the next lines can be read sooner. The words get a little smaller with 4.
- **Videos and MP3 in the karaoke search:** on a phone or tablet, the search has **All**, **MIDI**, **Videos** and **MP3**. Videos are the karaoke videos of your Tube-oke lists; MP3 are the songs of your music library. Tap one to play it there.
- **The party name on the photos:** the collage's title line is the party's own name (Party settings > the party name), not "RemoteTunes".
- **Party photos:** Karaoke > menu > *Party photos* (and Party settings) shows every party's photos, newest first. Look at them big, **hide** a photo from the guests (it stays on the phone), share, put in the phone's gallery, or delete (with **Undo**). Hold a photo to choose several; each party has its own menu (choose all, hide all, share all, delete the party). *Keep them for*: **Forever** (at first), **the last 10 parties**, or **3 months**.
- **Song names with capitals:** the song pack's titles and artists show with a capital letter on each word ("How Do I Live Without You"). Only how they show: the pack is not changed. Settings > Sound > *Song names with capitals* (on at first) and *Make the names again*.
- **A faster start:** the names with capitals and the songs' order are made once and kept beside the pack, so a start (on a TV most of all) reads them instead of sorting 60,000 songs again. They are made again when a pack or your own songs change.

## 1.0.143 — How loud the melody is, copying to older TVs, and choosing the videos

- **The melody has a volume now:** the melody button no longer just turns it on or off. Each tap makes it one step louder: **0%, 25%, 50%, 75%, 100%**, then back to 0%. 0% is the old "off" (you carry the tune); 25% or 50% is a soft guide in the background. The button shows the level. It works the same everywhere: the karaoke player, the MELODY key on the party keypad, the host's page, the TV's remote bar, and the singer's own phone while they sing. Holding the button still chooses which instrument is the melody.
- **Now singing on the TV's own party:** on a party the TV runs by itself, the guests' and the host's pages said "Nobody is singing" even while someone sang. They show the song and the singer now.
- **Copying songs to an older TV (like a Mi Box on Android 9):** every file failed. The app could not write files there: older Android needs its own storage permission, which the app never asked for, and the TV said it could write when it could not. Now the TV asks (choose **Allow**), and the copy works. If a file still fails, the log says why.
- **Choose which videos to copy:** on *Copy songs to this TV*, BGV (and BGP) have a **Choose** button: tick the videos (or pictures) to copy one by one, or a whole folder at once. The choice is kept for that TV, also for new songs copied later.

## 1.0.142 — Tidy the names of your own karaoke songs

- **Tidy song names:** Karaoke > menu > *Tidy song names* looks at your own songs (RemoteTunes/MyKarMid) and proposes better names. It finds which side is the title and which is the artist (with the song pack's nearly 60,000 songs: a song the pack has gets the pack's own name), takes out who made the file and web sites ("Kar by …", "Eldeen", "warezx10.blogspot.com", "Words & music …"), and tidies capitals, underscores and "(1)" copies. Each change can be ticked off, swapped (⇄) or changed by hand; the ones the app is not sure of say *Check*. *A capital letter on each word* can be turned off.
  - The title and artist are written inside each file, and its name changes (its number stays). Playlists, keys, history and everything else that remembers a song follow the new name.
  - **Undo last** puts the songs of the last clean-up back as they were.
- **Edit title and artist** on one of your own songs now changes the name in the list too (before, only the file's inside changed).

## 1.0.141 — The melody on or off, and the sleep timer fades out

- **The melody, on or off:** a karaoke song has an instrument that plays the tune you sing (the guide melody). Turn it off and only the band plays: you carry the tune, like a real minus-one. Turn it back on to hear the tune again. It changes at once, in the middle of a song, without losing your place, and works on the TV too. The app finds which instrument is the melody by itself: for about 9 songs in 10 it is sure, and many songs have it on two instruments (both go quiet).
  - **In the karaoke player:** the note button at the top (and in full screen). Hold it to choose which instrument is the melody, for a song where the app guessed wrong or found none; that choice is kept for the song.
  - **At a party:** the new **MELODY** key beside KEY and TEMPO on the song keypad (hold it to choose the instrument); *Melody of this song* on the host's page (Now playing); and *Melody* on the TV's remote bar.
  - **The singer decides:** on their own phone, the one singing (and their duet partner) gets a *Melody: On/Off* button while they sing. Before singing, *Sing my songs without the melody* under the search sends each song they reserve without it, and a *Melody* / *No melody* button on each of their waiting songs changes it. The host can take that away: Party settings > *Singers can turn the melody on or off* (on at first; also on the host's page).
  - **Setting:** Karaoke settings > Sound > *Melody*: songs start with it (on at first) or without it.
- **The sleep timer fades out:** the music gets softer over the last 30 seconds, pauses, and its volume is back for the next time. *Fade out at the end* in the sleep timer (on at first; not used with *Play last song to end*, where the song ends by itself).

## 1.0.140 — Guests cheer, search by number and get the photos; a new look for the guest and host pages; change pack songs; text on the collage

- **A new look for the guests' page and the host's page**: dark glass panels over teal and magenta light, big buttons, the parts of the page in a bar at the bottom, and a *Connected* light at the top (it says *Reconnecting* when the phone cannot be reached).
- **Sounds for guests**: a *Sounds* part on the guests' page with **Cheers** and **Applause** (and **Boo**, if the host turns it on). They play at the party over the song, on the TV when it has the sound. Each guest waits 5 seconds between sounds. A file named cheer, applause or boo in RemoteTunes/Guest sounds plays instead of the app's own. Settings: *Guest sounds* (on at first) and *Boo too* (off at first).
- **Keypad search for guests**: on Songs, the **Keypad** tab types a song's number like the karaoke machine; the song shows as soon as the number is one, then *Reserve*. Each guest's phone remembers whether they like Search or Keypad.
- **Say a song**: under the search box, a reminder that the keyboard's microphone types what you say.
- **Photos for guests**: with the photo collage on, a *Photos* part shows this party's collages; tap one to see it large and *Download* it. Earlier parties' photos show only when the host turns on *Guests see earlier parties' photos* (off at first). Kept photos now go in a folder for each party.
- **Host page: edit playlists**: *Edit* opens a playlist to rename it, move its songs up or down, take songs out, add songs, *Save as new* (a copy under a new name), *Save file*, or *Delete* it.
- **Host page: more settings, in groups**: Settings now has tabs: *Now playing* (volume, key and now the **speed** of the song), *Background* (video, moving colours or the camera behind the words, **Next** video, pick any video in RemoteTunes/BGV, the rotation and how long a video stays), *Party flow* (announcements, countdown, instrumental timer, calling the next singer, long breaks, duet turns), *Scoring* (auto score and how generous, music after the last words, when the score shows, confetti, top scores), *Queue & guests* (cooldown, prevent duplicates, Allow FIRST, sharing lists, quiet hours with their times and volume) and *Photos & sounds*. Each change is kept on the main phone, like its own settings. The party code, the port and the YouTube key stay on the main phone only.
- **Fixed: a song stuck behind *Select a Song***: a song played on the score card just as the card went away kept playing with the background video, but the stage showed *Select a Song* over it. It now shows the song. A song reserved at that moment now starts on its own too.
- **Change songs of the song pack**: a pack song's menu has **Copy out to edit**: the song is copied as a plain .kar into RemoteTunes/MyKarMid/Edited, with its number in the name. Change it there with any editor, on the phone or a computer: it plays instead of the pack's song of that number, with its own title and artist, everywhere (lists, parties, guests, the TV). *Edit title and artist* now works for pack songs too (it copies the song out first). **Use the pack's version** deletes your copy. Edited songs say *Edited* under their name.
- **Fixed: two copies of the app at once**: opening the Party icon after leaving the app with Back could start a second copy of the app beside the first, with a second party on another port; the songs of one played behind the other's empty stage. There is only ever one copy now: every icon comes back to it. And inside that one copy, the Party icon told twice at once (Android sometimes does that) no longer opens a second party under the first: guests on the old address sang to a party nobody could see, while the QR showed the new one.
- **Text on the photo collage**: a strip under the pictures (no face covered) with the song, *Sung by* the singer, the date and RemoteTunes. Setting *Text on the collage* (on at first), with each line on or off: Song, Who sang, Date, App name. On the host page too, under Photos & sounds. Kept collages and the guests' copies have the text.

## 1.0.139 — Karaoke Night straight into a party, and the collage on the TV

- **Karaoke Night has a Party button**: the party opens with the night's songs already waiting, in the setlist's order (no *Add all* in Playlists any more).
- **The photo collage shows on the TV too**, when the party's sound is on a TV. It goes when the next song starts, after 15 seconds, or when it is tapped on the phone.
- **Duets come back with the last queue**: when a queue is brought back after the app closed, a duet keeps its partner.
- **YouTube songs follow quiet hours**: they play at the quiet volume too, on the phone and on the TV, and get loud again when quiet hours end mid-song.
- **Admin: Put an icon on the home screen**: RemoteTunes, Ambience or Party. Android asks first (tap *Add*). Not offered while *Hide the other icons* is on.
- **Empty screens say what to do, with a button**: an empty library has *Add a folder*, an empty queue has *Open the Library*.
- **The party keypad's Key and Tempo − and + buttons are bigger**, so they are easier to hit mid-song.

## 1.0.138 — The Party icon opens straight to the party

- **Admin: "Ending the party needs the password"** (off at first). With *Karaoke only* on, End Session no longer asks for the password unless this is switched on. The party's settings still ask.
- **The Party icon** (and *Karaoke only*) no longer shows the player and the list of songs for a moment first: a dark *Opening the party…* shows until the party is up.

## 1.0.137 — Setlists, Party and Ambience icons, a karaoke-only admin, a photo collage, and host settings

- **Setlists** (in the menu): the app makes a list of songs for you, about 50 minutes long. **Karaoke Night** is made from the karaoke songs: the ones sung at parties before and those in your karaoke playlists come first, lively ones open and close the night, the crowd favourites are in the middle, and never more than two slow songs in a row (how lively a song is comes from its tempo). Save it as a karaoke playlist, then in the party: *Playlists*, *Add all*. **Warm Up** (songs you know, from easy to lively), **Chill Session** (slow and soft) and **New to You** (never played, or not for two months) are made from your music: play them, or save them as a playlist. *Regenerate* makes another list; drag a song to move it, swipe it away to take it out (with *Undo*). The last list of each kind is kept. Nothing goes on the internet.
- **Two more icons on the home screen (phones and tablets):** *Party* opens straight into the karaoke party (even when *Start on Party Mode* is off), and ending the party closes the app. *Ambience* opens Ambience, and leaving it leaves the app (the sounds keep playing, as they do when Back leaves the app). Drag them out of the app drawer like any app.
- **Admin, for a party phone friends may use:** there is no button for it. On the party's keypad type *000000* and press Play, then the admin password (chosen the first time; the phone keeps only a scrambled copy). **Karaoke only:** however the app is opened, it goes to the party; ending the party, its settings and Back ask for the password. **Hide the other icons:** the RemoteTunes and Ambience icons leave the home screen and the app list until turned back on (the Party icon stays). Forgot the password? Only clearing the app's data removes it.
- A shortcut tapped while a party is on show no longer closes the party screen: the app just comes forward.
- **Settings on the host's page:** a new *Settings* tab on the second phone that runs the party. It has the volume, the key of the song being sung, songs per person, fair queue, lock the room, scores, quiet hours, YouTube songs, and whether guests can remove their songs or stop their own turn. Changes reach the main phone at once and are kept.
- **Photo collage** (party settings, off at first): the phone or tablet showing the party takes 4 pictures of the singer with its front camera while the song plays, and shows them together beside the score when the song ends. **Keep the photos** (off at first) saves each collage in RemoteTunes/Party photos; otherwise it is gone once shown. Both can be switched on the host's page too. Never on a TV.

## 1.0.136 — The TV's saved logs come to the phone

- **Logs saved on the TV come to the phone:** when the phone links to a TV, it brings the logs saved there with *Something went wrong? Save a log* (only the ones it has not got). A message says so, with a *Read* button. They are kept in RemoteTunes/Logs/TV and the TV's name, and the *Where should the music play?* sheet has *Logs from this TV* while that TV is connected.

## 1.0.135 — A log button in the TV party's menu

- **"Something went wrong? Save a log"** in the TV party's menu: what the TV did lately goes in a file on the TV (RemoteTunes/Logs), and the TV says its name. Whoever is at the TV can save it when something goes wrong, for the owner to read later.

## 1.0.134 — Quiet hours, and new songs to the TV

- **Quiet hours for the party** (off at first; Party settings, *Quiet hours*): between the times you choose (10 pm to 7 am at first) the songs play softer (40% of their volume at first), and guests cannot add songs. The songs waiting are still sung, and the host can still add songs. It starts and ends by itself, even in the middle of a song. YouTube songs keep their own volume.
- **New songs go to a TV you copied to before:** when the phone links to that TV, it looks for songs that are new on the phone (in the folders you copied the last time) and says how many there are, with a Copy button. On the copy screen you can set it to copy them by itself, or not to check.

## 1.0.133 — Duets, a home-screen player, and colours from the cover

- **A song in the party's queue can be a duet:** tap the people icon on a song in the queue (or *Duet* on the guests' page for your own song, or on the host's phone page) and give the name of whoever sings with them.
- **The lines are shared out:** each line shows whose it is, with the name in that singer's colour (blue for the first, pink for the second). The lines the song sings more than once (the chorus) are for both, in yellow. On the phone and the TV alike.
- **Take turns by verse or by line:** Party settings, *Duets take turns*.
- The announcement, the queue and the score say both names ("Ana & Ben"). A duet counts as a song for each of the two (in the fair queue and the top singers), and neither of them can score it.
- **A player on the home screen:** long-press the home screen, *Widgets*, *RemoteTunes player*. It shows the song and its cover, with previous, play or pause, and next. A tap on the song opens the app; with the app closed, the buttons open it.
- **Now Playing takes its colour from the cover:** the top of the page is tinted with the song's cover colour, and it changes with the song. Settings, *Colours from the cover* (on at first) turns it off.

## 1.0.132 — The TV's free space on its start page

- **The TV's start page shows its free space** ("Free space on this TV: 5.2 GB of 8.0 GB"), so you can see before copying songs from a phone whether they fit.

## 1.0.131 — Copy the songs from the phone to the TV

- **Copy songs to this TV:** with the phone linked to a TV, the *Where should the music play?* sheet has **Copy songs to this TV**. It shows how much room the TV has, what it has already, and copies the rest of the RemoteTunes folder (the songs, the packs, the backgrounds, the score and applause sounds, the fonts and the vocal numbers) so the TV can hold a party with no phone. Of the sound fonts, only the two the party uses (Platinum Major and Reyna SE) are ticked at first.
- What the TV has already is skipped, and a copy that stopped (the phone went away, or Stop) goes on from where it was the next time. The TV shows how far the copy is.
- If the TV may not keep files yet, the phone says so and can open the TV's setting for it.
- The release build downloads its tools from Google's copy of Maven Central first, so a busy Maven Central (which stopped the 1.0.130 build) no longer stops a release.

## 1.0.130 — A party on the TV alone

- **The TV can hold a party by itself, with no phone:** put the songs and the rest in the TV's RemoteTunes folder (as on a phone), then press **Start a party** on the TV's start page. Guests pick songs from their phones with the QR code (the page is called *Aaliyah-oke* until it is given a name in the settings), or with the remote's number keys.
- **The TV's "Select a Song" page has the QR code in the corner** for guests' phones, and says where the menu is. During a song, the bar's last button is *Party menu*.
- **YouTube songs in the TV's party:** links from the guests' page and the saved lists play on the TV, as in a phone's party.
- **Host phone in the TV party's menu:** a QR code for the host's page, so the host runs the party from their phone (the queue, skip, the settings). It shows only from the menu, as whoever opens it is the host.
- **The next line shows by the middle of the line being sung**, on the two rows (phone and TV), so the singer always sees what comes next. Before, with a long "line stays" time, it came only just before it had to be sung.
- **The BGV key changes only the background.** How the lines come in (Rise and fade, No effect...), how long a sung line stays and how dark it is behind the words are in **Settings → Lyrics**, on the phone and the TV.
- **Background (BGV) in the TV party's menu**, kept at once.
- **Sound font in the TV party's menu:** the files in the TV's RemoteTunes/SF folder (and the one that comes with the app); the next song plays with the one chosen.
- **Find a song opens the TV's keyboard at once**, so the words can be typed.
- **The TV opens straight into its party** when it has the songs (a box on the start page turns that off). **Show start screen** in the menu leaves the party; *Start a party* brings back the songs that were waiting.
- **Menu or Back during the TV's party** opens its menu: find a song (by number, title or singer), show the QR code large, skip the song, the party settings, and end the party (it asks first; the recap shows, then the start page comes back).
- A phone that connects to the TV ends the TV's party; the waiting list is kept for the phone's own party.
- **The TV's background videos come from its own folder** in its party, with nothing sent over the network.
- **The score sound is no longer cut off by the applause on the TV:** both play to the end, over each other.
- The card between two songs says "Ana is singing" instead of "Sung by Ana".

## 1.0.129 — A TV taken mid-song, and the recap on the TV

- **Connecting a TV in the middle of a song moves the song to the TV**, from where it was (paused stays paused). Before, the song went on on the phone and only the next one played on the TV, so the TV looked as if it had not connected. A YouTube song moves too.
- **The party recap shows on the TV**, not only on the phone (the TV did not know it and left it out).

## 1.0.128 — Background videos on more TVs, and a log of connecting

- **Background videos on TVs that could not play them:** on some TVs (a Smart TV Pro) every video failed at once, as the TV could not draw it the usual way. The TV now tries such a video again drawn another way, and keeps to that way for the rest. (A 4K video may still be too much for a small TV: 1080p or 720p is safer.)
- **The log says how connecting went:** which TVs were found, which one was chosen, and why connecting failed, on the phone and on the TV. These lines and the problems stay in the log however busy the party gets, so *Send log* still has how it began. The whole reason of a problem is kept too.
- **"Connecting to …"** shows while the phone connects to a TV, so a slow TV does not look like nothing happened.
- **The cheer no longer cuts off the score sound:** both play to the end, over each other.

## 1.0.127 — The party recap

- **When a party ends, the night shows in one screen**, on the phone and on the TV: how many songs and singers and how long it went on, the star of the night (best average), the best song, who sang the most, the song sung most, and the top five singers. Tap to close. It replaces the plain list of scores.
- **Last party:** the recap is kept. See it again in Karaoke settings > *Last party*.
- **Room sound only with the studio engine:** Android's own room sound does nothing on many phones, so with the usual engine the rooms are greyed out and nothing is sent. A room you chose is kept for when the studio engine is on.

## 1.0.126 — The cheer comes with the confetti

- **The cheer plays from a score of 70**, the same as the confetti (it used to wait for 80). Put a sound in RemoteTunes/Applause and pick it in Karaoke settings > *Cheer sound*.

## 1.0.125 — Pixel letters for the words

- **Two pixel fonts for the words:** *Pixel* (rounded, easy to read) and *Arcade* (blocky, like an old game). Pick one in Karaoke settings > *Lyrics font* (or the *Background* sheet on the stage), next to *Original* and any fonts of your own in RemoteTunes/Fonts.
- **The TV shows the words in the same pixel font** as the phone. (Fonts of your own stay on the phone, as the TV does not have them.)

## 1.0.124 — Background videos on the TV at once, and a small party lock

- **A background video shows on the TV straight away**, also with *Send them to the TV* on. The TV used to wait until it had copied the whole video (a big one takes minutes on a slow TV or Wi-Fi) and kept its own background until then. Now it plays the video from the phone while the copy comes, then goes on with the copy.
- **The party lock without a TV is a small lock in the top right corner**, not a card over the party. It stays faint and brightens when the screen is touched; hold it to unlock, as before. With a TV the phone still goes black and dim.
- **The phone's log has the TV's side too:** when something goes wrong on the TV (a video it cannot play, a picture it cannot show), the TV tells the phone at once, so the phone's log has it even when the TV is gone before *Send log*. The log also says which version the TV runs, and keeps the whole reason of a problem (it used to be cut short).

## 1.0.123 — Get ready, confetti your way, and the words after a break

- **The next singer is called to get ready** near the end of a song: *GET READY*, their name and their song show at the top of the stage and the TV, and their own phone (the guest page) shows *Get ready! Your song is next.* and buzzes. With *Say it aloud* on, a voice calls them too. Party settings: *Call the next singer* (on at first) and *Call them* 15 to 60 seconds before the end (30 at first). A singer whose next song follows their own is not called.
- **The words after a long break start afresh.** In the two-row lyrics, the line already sung no longer stays on its row through a break: once the last line before the break has been read, both rows show the two lines after it, the first one on the top row. On the phone and on the TV.
- **Confetti your way:** party settings, Scoring: *Confetti* (Off, A little, Usual, Lots, A storm), *Confetti for* (2 to 15 seconds; in a long one it keeps coming down all along) and *Confetti for every score*. The TV follows the phone's settings.

## 1.0.122 — Sideways, on a phone and a tablet, and party fixes

- **Guests can connect with mobile data on.** With mobile data on, the party's QR code could hold the mobile network's address, which no guest can reach. Mobile data (and a VPN) are now left out, and the Wi-Fi address comes first, then the phone's hotspot and Direct Connect. This also fixes the address for the TV, the computer page and Remote playback.
- **Tap a QR code to copy its link**, to paste it in a chat for a guest who cannot scan: the party invitation, the host remote and the QR on the stage between songs. *Link copied* shows on the code. On Direct Connect's Wi-Fi step it copies the Wi-Fi password.
- **The picture behind the words (BGP) shows on the TV too**, like the videos (BGV). Party settings: *Background on the TV* (was *Background videos on the TV*) and *Send them to the TV*.
- **Send log tells more about the TV background:** when it was not sent (the setting is off) and when the TV cannot play a video or show a picture, and why.
- **The song again in a long break:** while only music plays in the middle of a song, the song's name, the singer and who is next show above the words, on the phone and on the TV, until a few seconds before the words come back. Party settings: *The song again in a long break* (on at first); *A long break is* sets how long counts.
- **The whole app turns with the phone.** Turn the phone or tablet on its side and every screen turns with it; before, the app was kept upright. To keep it upright as before, switch off *Settings → Playback and sound → Turn the screen with the phone*. With it off, the karaoke, the party stage and the full-screen lyrics still turn, as they always did.
- **Tabs on the left when sideways.** On a sideways screen the bottom tabs (Now Playing, Library, Search, Queue) move to a rail on the left, so the songs get the full height.
- **Now Playing side by side.** On a wide screen the cover sits on the left and the title, words and controls on the right, instead of a squeezed cover over a squeezed row of buttons.
- **On a phone, turning it is enough.** Turning the phone sideways opens the big sideways player on Now Playing, and plays a Tube-oke video full screen (also when the video starts while the phone is already sideways). Standing it up goes back. A tablet stays on the normal screens, because sideways is its usual way.
- **Tablet fix:** a tablet held sideways no longer jumps into the full-screen player or Tube-oke full screen by itself. The tilt sensor reads a sideways-made tablet as turned, so the screen's shape is used instead.
- **Settings-style pages stay readable on a wide screen.** Settings, Help, What's new, Skins, Backup, Diagnostics, Music folders, Tag clean-up, Play on a computer and Remote playback keep their text in a centered column instead of one line across the whole tablet.
- **The equalizer in two halves when wide:** the sliders on the left (taller), the presets and the rest on the right, with no scrolling past the sliders.
- **Shorter top bars on a sideways phone**, so there is more room for the page.
- **Pop-ups that fit:** dialogs that could run past the bottom of a sideways phone now scroll (Ambience, the cloud upload, karaoke tags, folder choice, album art), and so does the Insights offer.
- **Turning keeps your place:** the page under the tabs stays as it was when the phone turns (a list stays scrolled where it was), and the sideways player closes again when the phone stands up.
- **Help** has a *Sideways* part.

## 1.0.121 — Add a playlist in the order you want

- **Add all asks for the order:** adding a whole playlist to the party queue now asks *As listed*, *Shuffle* or *A–Z* (by title). This is on the host companion page (Add all) and in the app's Set Lists. Before, it always went in as listed.

## 1.0.120 — The camera behind the words

- **The phone's camera as the background:** *Behind the words* (BGV on the party keypad, or the background button on the full-screen lyrics) has **Front camera** and **Back camera**. Front: the singer sees themself as they sing. Back: the room and the crowd. On the party stage a flip button beside the BGV button turns it around. The background videos don't take turns over the camera. It's only on the phone or tablet (a TV keeps its own background). No sound is taken, and the camera is let go when the app is left or the screen goes off.

## 1.0.119 — Reyna numbers on the TV

- **The TV's Karaoke tab follows *Type Reyna numbers*.** With that party setting on, each song shows its Reyna number (or — when it has none), typing a number finds songs by their Reyna number, and *Enter* on a typed number reserves that Reyna song. Songs picked from the list work as before. With the setting off, nothing changes.

## 1.0.118 — The queue comes back, the TV remote, and a lock for a phone party

- **The party lock without a TV keeps the screen on:** when the phone or tablet *is* the party screen, locking leaves the lyrics in sight and only stops touches. Hold the lock button to unlock, as before. With a TV, the phone still goes black and dim.
- **The queue survives the app closing:** the waiting songs are kept on the phone. If the app closes during a party (an update, or Android stopping it), the next party asks *Bring back the last queue?* and the songs come back with who asked for them, numbered pack songs too. They wait for **Start the queue** on the stage, so the TV can be linked first. Playing any song by hand starts the party as usual. Ending the party lets the queue go, and a queue more than a day old is not offered. Party settings → Queue → *The last queue*: *Ask*, *Always bring back* or *Never*.
- **Swiping the app away closes it for real during a party.** Before, the old party stayed in the background holding its address, so the next party moved to another one (8081) and guests who knew the old address could not get in.
- **The invitation shows the phone's own network (192.168.49.1) only while Direct Connect is on.** Android can leave that network up after; the address was useless then.
- **A keyboard remote's number keys choose songs on the TV.** During a phone's party on the TV they type on the party keypad (*Enter* reserves, *Backspace* takes a digit back), and the number shows on the TV, also over the words while a song is sung. On the TV's own Karaoke tab a number (or a letter there) goes straight into the search box; *Enter* reserves that number, or the first song found.
- **The song's name under a typed number now shows on the TV.** It used to make the TV drop what the phone sent, so the TV could stay a digit behind.
- **The party keeps its usual address (8080) after a restart.** A party taken up again on another port keeps that one open too until it ends, for the guests' pages still open there.
- **The host's companion page has tabs and playlists:** *Queue*, *Add*, *Playlists* and *Scores*. Under *Playlists*, *Add all* puts one of the main phone's playlists in the queue. *Save the queue as a playlist* keeps the waiting songs as a playlist on the main phone and saves a file of it on the companion phone (in Download); *Save file* does the same for any playlist. In the companion phone's own karaoke: *Playlists*, *Import playlists*.
- **Instrumental timer:** while only music plays (before the first word, and in a long break), a ring in the corner counts down the seconds until the words, on the phone and on the TV. The 3-2-1 takes over at the end. Party settings, Party: *Instrumental timer*; *A long break is* sets how long counts as a break.
- **TV remote: the ring no longer vanishes.** Pressing an arrow could put it on nothing you could see (for example Right from *Library* to reach *Karaoke*), so the next press seemed to do nothing. Now it always goes to a button.
- **TV remote: the search boxes let go.** Once the ring was in the Karaoke or Search box, no arrow got it out again. Now up and down always leave the box, and left and right leave it at the start or end of the words.
- **The host's song list follows *Type Reyna numbers*:** with it on, the SONGS tab shows the Reyna numbers and sorts by them. Songs without one show a dash and come last.

## 1.0.117 — Karaoke on the home screen, and Reyna songbooks

- **Hold the RemoteTunes icon** on the home screen: the shortcuts are now *Ambience*, *Karaoke*, *Cloud Library* and *Audio Books*. *Online Library* left the list to make room (home screens show four); it is still in the Library.
- **Songs without a Reyna number show a dash** while *Type Reyna numbers* is on, on the guests' page and the stage, so nobody types a number that means another song. They are found by their title.
- **The guests' song lists line up:** the numbers take the same width, short or long, so the titles start in one line.
- **Saved: a song taken out of favourites leaves the list at once,** not only after going to another tab and back. The others stay where they are.
- **The printed songbook can have the Reyna numbers:** *Make a songbook* has *Numbers: Ours / Reyna*. With Reyna, only the songs that have a Reyna number are in it, under that number. It starts on Reyna when the keypads take Reyna numbers.

## 1.0.116 — Platinum Reyna numbers

- **Type the numbers from a Platinum songbook.** With a `machine-numbers.csv` beside the song pack in `RemoteTunes/DATA`, Party settings → Sound has *Type Reyna numbers*. When it is on, the keypad of the party screen and the Karaoke keypad take Reyna numbers, and the stage shows a song's Reyna number. Songs that have no Reyna number are found by searching.
- **The guests' page follows it too:** with the switch on, guests see the Reyna number where our number was, in the search, the songbook, the Overview and their saved songs. Songs without a Reyna number keep ours and are found by their title.
- **The Reyna number shows with a song** in the song list, and searching for it finds the song.

## 1.0.115 — More for the guests, and playlists to take along

- **The guests' Overview** now also has *Try one of these* (tap + to reserve), *Most sung*, *Top scores* and *Recently played*, and a QR code with the address so a guest can bring a friend. It shows the same pages as the party screen between songs (Party settings).
- **Share ⋮**, a button of its own in the guests' *Saved* tab: share the list, copy the songs, add copied songs, and the new *My lists the host keeps*. The host keeps each guest's saved songs under their name; now all of those lists can be found again, not only the newest.
- **No party code in the guests' address**, unless *Party code in the address* is on in Party settings. The address is then the phone's alone, like `192.168.100.11:8080`: short enough to type, and the same at every party if the router always gives the phone that address. Turn the code on with Wi-Fi that strangers use.
- **A guest's saved songs come back by themselves** when the address changed, if only one list is kept under their name and no other guest here has it. Otherwise the guest is still asked.
- **Guests can change their name**, with *Change name* at the top of their Overview. Their waiting songs go with them. A name another guest has is free again once that guest's page has been away a minute: a guest who came back at a new address and became "Dante 2" can be Dante again.
- **Export playlists** and **Import playlists**, in the ⋮ of the karaoke Playlists tab: to take playlists to another phone. A song is found there by its name when its number or folder is not the same. The guests' saved songs go along too, and come back to each guest who joins there under the same name.
- The *recording is kept* message goes away by itself; it used to stay and cover the words. The *Undo* message in the queue does too.
- The karaoke screen shows the name from the song list, and names recordings after it. Some songs showed a leftover name from inside the file.
- The *My recordings* button is no longer cut off while a part of the song repeats.

## 1.0.114 — Practise a karaoke song, and Back on the TV

- **Practice**, the cap button on a karaoke song: *From here* and *To here* make a part of the song play over and over, a whole line at a time. *Record* records you singing, and the button beside it plays your recordings (kept in `RemoteTunes/Recordings`). With the music on the phone's speaker it is in the recording too; with headphones only your voice is.
- **On the TV, Back goes from the song that plays to the library**, with the music playing on, and Back there returns to the song. The phone is only disconnected when Back is pressed twice, or with the new *Disconnect* button.

## 1.0.113 — Add karaoke files from a zip

- **Add karaoke files**, in the Karaoke menu: pick a zip that someone gave you (songs, background videos, soundfonts, and so on) and each file goes to its own folder. Files you already have stay as they are, and the zip can be deleted after.

## 1.0.112 — Lock the phone, the party goes on

- **The phone can be locked during a party.** Some phones stop an app a few seconds after the screen goes off, and then the TV and the guests lose it. While a party runs, or the phone is connected to a TV, the app now plays a silent sound that keeps it awake.

## 1.0.111 — Party sounds on the TV

- **With a TV, its speakers do the talking:** the name of the next singer, the sound of the score, the cheer and the spoken numbers. *Voice and sounds on the TV*, in the party settings, puts them back on the phone. Both the phone and the TV need this version.
- **Party lock:** the lock button on the party screen makes the phone black and dim, and it takes no touches, while the party goes on. Use it instead of the power button. Hold the button it shows to unlock.
- Fixed: on the TV, a song could end with a score when it had only just begun.

## 1.0.110 — Guests share their lists

- **Share my list:** in *Saved*, the sort button's menu. With everyone: the others find it under *Shared*, to pick songs from or to save all of it. Or give it to the host.
- **A list from a guest becomes a playlist:** the host is told, and accepts it in the host panel, *Playlists* (or in *Karaoke*, *Playlists*, after the party). YouTube songs go to a Tube-oke list of the same name.
- *Guests can share lists* in the party settings, *Queue*, switches it off.

## 1.0.109 — A songbook to print

- **Make a songbook:** *Karaoke*, then the menu, then *Make a songbook (PDF)*. All your songs with their numbers, by title or by artist; or only one letter or one artist. It is saved in RemoteTunes/Songbooks.

## 1.0.108 — Saved songs come along

- **Saved songs stay when the address changes:** the host's phone keeps a copy of each guest's saved songs, and offers them when that name joins again. *Remember guests' saved songs* in the party settings switches it off.
- **Take them to another party:** in *Saved*, the sort button's menu has *Copy my songs* and *Add copied songs*. The songs are found by their title and artist, as other hosts number them differently; those a host does not have stay in the list, greyed out.

## 1.0.107 — A star for YouTube songs

- **Guests can save YouTube songs too:** each video has a star now, and goes into the *Saved* tab with the other songs. Saved videos work at other parties that take YouTube songs.
- **More room for song titles:** *Reserve* is a **+** now, and the star is smaller.
- **The guest page has two halves:** *Overview* (who sings now, the score to give, what is coming up) and *Songs* (search, songbook, saved, YouTube). The buttons are at the bottom; the song being sung stays in the heading.
- **Name your party:** *Party name* in the party settings shows at the top of the guests' page and the invitation.
- **Stop my turn:** the guest who is singing can stop their song from their phone, and the next one plays. It can be switched off in the party settings, *Queue*.

## 1.0.106 — Guests can sort their saved songs

- **Sort your saved songs:** one button on the guest page's *Saved* tab opens a menu: title A–Z (how it starts), artist A–Z, recently added, most reserved, or a shuffle. The phone remembers the choice.
- **Icons for the guest page's tabs:** *Search*, *Songbook*, *Saved* and *YouTube* are icons now; the open one also shows its name.

## 1.0.105 — No captions on YouTube videos

- **YouTube captions start hidden**, in Tube-oke, the party and on the TV, so they don't cover the karaoke words. On the phone, the video's own CC button can bring them back.

## 1.0.104 — YouTube songs in the party

- **Guests add karaoke videos from YouTube:** a new *YouTube* tab on their page. *Find it on YouTube* opens YouTube with their words; they copy the link of a video and paste it. With your own YouTube key they can also search right on the page.
- **One queue:** karaoke files and YouTube songs take turns, with the same rules and scores, on the phone or the TV. The host adds them with the red button in the host panel (*Songs*).
- **Kept for next time:** each video that is sung goes once into your Tube-oke list *Party songs*. Settings for all of it are in the party settings, *Queue*. The TV needs this version too.

## 1.0.103 — Songs end properly

- **The end of a song is not cut any more:** the music plays to its last note and rings out for a second before the score. Before, it was cut 4 seconds after the last word began. *Music after the last words* in the scoring settings makes it fade out sooner.
- **The words make way for the music:** in a long instrumental part they fade out, and come back before the 3-2-1. After the last words they go too. Choose how long, or *Never*, in the lyrics settings.
- **Background videos, what to include:** in the party settings (*Videos*), tap a folder to leave it out of the rotation, or tick videos one by one. One that is showing goes at once.
- **Silence at the end of a song file** is skipped.
- **Count after long breaks:** you choose how long a break must be, 5 to 30 seconds.

## 1.0.102 — Lyrics like a karaoke machine

- **New look for the two rows of words:** big white letters with a black edge that turn pink, with no dark box behind them. It is now the default; *Original* brings the old look back.
- **Smooth colour:** the colour flows through the words instead of jumping a word at a time, on the phone and the TV. You can turn it off. Both are in the karaoke settings and in the background window. On the TV they need this version there too.
- **Background videos and pictures:** choose them from thumbnails, as a grid or a list (top right), one folder at a time.
- **Party screen:** the new button at the top right changes the background video at once. Hold it to see them all.
- **The start of a song is tidy:** the 3-2-1 now counts down to the first word (or before the music, as it was: a setting), the words wait for *Next up* to go, and the song's name is not shown twice.
- **Idle screens:** when nobody types for a while, *Select a Song* makes way for full-screen pages that take turns: recently played, latest scores, singers tonight, top scores, most sung, songs to try and the QR code to join. Choose the pages and the times in the party settings.
- **Top scores** are kept from one party to the next, and are in the backup. A score that beats the singer's best gets a *New best!* badge.
- **Guests are told what is wrong:** when the code has changed or the phone cannot be reached, their page says so at the top instead of finding nothing. The code and the guests also stay when the app closes and opens again, until you end the session. A favourite song's star is now bright yellow.
- **Direct Connect:** for a place with no Wi-Fi. Guests join the phone's own Wi-Fi: turn it on with the antenna button in *Join Karaoke*, then they scan two codes.
- **Party settings in tabs,** with a live preview of the lyrics: colour (or another one for each song), size, outline, shadow and position.
- **3-2-1 after long breaks** in the music, not only at the start.
- **More party settings:** which folders the background videos come from, *Easy*, *Normal* or *Hard* scoring, a keypad voice that always speaks, and a lock that lets no new guests in.

## 1.0.101 — The update that could not be built

- **1.0.98, 1.0.99 and 1.0.100 never reached your phone** because building them failed. This version has everything from all three.
- **TV link:** with the phone unlocked, it now keeps trying for two minutes after a break instead of one.

## 1.0.100 — The TV stays connected

- **Locking the phone no longer ends the TV link:** the first time you connect a TV, the phone asks if RemoteTunes may run when locked. Choose *Allow* (also in Settings > *Keep running when locked*).
- **After a break:** the phone keeps trying for up to five minutes while it is locked, and the TV waits for it. Music that stopped coming is fetched again from the same place, and a song chosen during the break is not lost.
- **Send log** now shows when the phone was locked or stopped by Android.

## 1.0.99 — Safer backups, TV screens that fit

- **Backup holds more:** Tube-oke lists, karaoke playlists, remembered keys, party and karaoke settings, and the genre, year, album artist and composer you typed. **Make a new backup after updating**; older ones do not have these.
- **Backup, restoring:** a large backup can be put back (it was refused over 100 MB). If something goes wrong half way, the phone stays as it was.
- **Ambience backup:** imported SBG sessions, your own journeys and how journeys play now come back too. If the Ambience set-up cannot be read, it is no longer written over.
- **TV:** the TV's own large text setting no longer breaks the screens. The karaoke words move above the buttons. The waiting page fills the screen. Lyrics and queue take turns. Long waiting lists end with *and N more*.

## 1.0.98 — Covers for many songs, saving from YouTube

- **A cover for many songs:** select several songs, *Edit details*, then *Look up a cover for all*. It searches with the first song; you tick what goes to all of them.
- **YouTube, saving songs:** on the YouTube site page, *Save songs* makes a tapped video go into the list you choose instead of playing. The small player has an add button too.
- **YouTube search:** a *Karaoke* button finds the karaoke version.
- **Send log** now also shows most TV, YouTube and party problems that were silent before.

## 1.0.97 — TV and party fixes

- **Tube-oke on a TV box:** a list could be asked for before YouTube's player was ready, and was then lost, leaving only the YouTube logo. It is now kept until the player is ready. If YouTube still does not start, the TV says so after 15 seconds, with the reason it knows.
- **The TV opens on Home:** after connecting, the TV shows its home screen. A song that is only paused on the phone no longer takes its place; one that is playing still does.
- **Covers on the TV:** a song with no cover shows the app's own cover.
- **Party and TV:** if the TV is lost or let go in the middle of a song, the song goes on from the phone where it was. Stop works on a song that began before the TV was connected. Leaving the party always lets the TV go.
- **Party on the TV:** a TV that is already connected for music is used by the party by itself, and goes back to its Home screen after. A song that was on the TV no longer hides the karaoke words.
- **The TV's new karaoke look:** two large rows of words at the bottom, as on the phone, with the song's name at the start. In a party it also shows *Select a Song* and the number being typed, *Next up*, the countdown, who is waiting, and the phone's background video. Karaoke settings > *Whole song on the TV* brings back the scrolling words.
- **The TV's remote in a party:** Next, speed and key work.
- **Edited song details** reach the queue and the TV at once, also from Tag cleanup and editing many songs.
- **Party guests:** one phone gives one score, even under a new name.
- **Safety:** after three wrong codes a TV waits a few seconds before it takes another. Android's own cloud backup no longer copies the app's data (use the app's Backup).
- **Party, quick taps:** two taps on Play no longer start two songs, and Stop works while a song is being got ready.
- **Send log:** when something goes wrong on the TV, press *Send log* at the top of the TV's Home screen. What the TV and the phone said to each other goes in a file on the phone, in `RemoteTunes/Logs`. The phone has the same button under Settings > *Diagnostics* > *Save the TV log*. The file has song and video titles, but no codes or keys, and is not sent anywhere else.
- **Open with:** RemoteTunes is no longer offered for every kind of file, only music and karaoke songs.

## 1.0.96 — Score delay and lyrics font

- **Score shows after:** Party settings > *Score shows after* (0, 1, 2, 3, 5 or 8 seconds, default 2) holds the score back after the last words, so the singer can breathe. *Stop* shows it at once.
- **Lyrics font:** Karaoke settings > *Lyrics font* (and the *Background* sheet on the stage) choose *Original* or any `.ttf` / `.otf` you put in `RemoteTunes/Fonts`. Each is previewed in its own letters. No font is shipped with the app.

## 1.0.95 — Announcements, cheers, remembered keys, set lists, host remote

- **Next up:** before each song the stage shows who sings what ("Next up: Ana, Boom Boom") for three seconds. Party settings > *Say it aloud* also has the phone's voice read it.
- **Cheer sound:** after a score of 80 or more a cheer plays once the number has counted up. Put sounds in `RemoteTunes/Applause`; pick one (or none) in Karaoke settings > *Cheer sound*.
- **Key and speed remembered:** Party settings > *Remember key and speed*: *Per song* (the song starts where it was left, whoever sings it), *Per singer* (that singer's last key and speed), or *Off*.
- **Set lists:** the playlist button in the host panel drops a saved playlist into the queue, and *Save the queue* keeps the waiting songs as a new playlist.
- **Clear (✕) in the other song searches:** the host panel's song search and the song list inside the karaoke player now have the clear button too.
- **Host remote on a second phone:** the host panel's remote button shows a QR code only you have. Scan it with your own second phone to run the party from it while the main phone stays on the TV: pause, skip to the next song, play next, move and remove songs, clear the queue, add songs by search, and see the leaderboard.

## 1.0.94 — Party night: leaderboard, reports, TV party screens, Open with

- **Stop plays the next song:** the keypad's Stop ends the song being sung (no score) and the next reserved song starts; with none waiting the select screen comes back. On the score card it just goes on.
- **Leaderboard:** the singers ranked by their average score (best, songs sung). It shows when you end a session, and from Singers > *Leaderboard* any time.
- **Guests order their own songs** with ↑ ↓ on the guest page (never moving other people's turns). The host's waiting list has *Play next*.
- **Report a wrong song:** guests tap *Something wrong with this song?* (wrong words, out of time, bad sound…), and the host has a flag in the host panel. They are kept in `RemoteTunes/song_reports.txt`; Karaoke settings > *Reported songs* lists them.
- **Favourites on the guest page:** a ☆ on every song and a *★ Favourites* tab, kept on the guest's own phone.
- **The TV as the party screen:** in the host panel, the TV button sends the songs to a TV (words and sound there), and the TV also shows the song table while nobody types and the score card with its count-up and confetti.
- **Open with:** a `.kar`, `.mid` or `.midi` file opened from a file manager or another app plays in Karaoke.

## 1.0.93 — Livelier score, songbook for guests, lyric effects

- **Lines wait to be read:** with the two lines, a sung line now stays 1.5 seconds after the next one starts (Background sheet: *At once*, 1, 1.5, 2 or 3 s) before the next line takes its place.
- **Videos start somewhere new:** with the rotation on, the stage opens on a different background video each time, not always the first one.
- **Songbook for guests:** the guest page has a *Songbook* tab next to *Search*: by title or by artist, a letter at a time (A–Z and #), 40 songs a page, each with its Reserve button.
- **Auto score:** with no guest votes, the score now follows how much of the song was sung through: 80 to 99 for a whole song, lower when the host skipped ahead through it. (It still cannot hear the singing; guest votes are the real score.)
- **Songs while idle:** when the select screen is left alone for 30 seconds (Party settings > *Show songs when idle*: 15 s to 2 min, or never) a list shows, number – title – artist, in the stage's own colours. It is the songs sung lately, or random ones before any was sung (switch *Idle list: recently played* off for random always). Typing a number puts it away.
- **How the lines come in:** with the two-lines layout, the Background button now also picks the effect: *Rise and fade* (as before, still the default), *No effect*, *Fade*, *Slide in*, *Grow* or *Drop*.
- **Livelier score:** the number counts up from 00 to the score, then the verdict shows, and a good score (70 and up) gets confetti.
- **Score sooner:** the song ends and the score shows a few seconds after the last words, instead of waiting for the music file to run out (many files play on in silence). Party settings > *Score right after the last words* turns it off.

## 1.0.92 — Waiting list on the TV, clearer guest page

- **Two lines like a karaoke screen:** with the two-lines layout the odd lines stay on the top row and the even lines on the bottom row; only the line just sung is replaced (while line 2 is sung, line 1 gives way to line 3), so nothing scrolls. The search box in Songs has a clear (✕) button.
- **Score sound:** a sound plays while the score shows after a song. Put sounds (`.mp3`, `.wav`, `.ogg`, `.m4a`) in `RemoteTunes/Score`; the first one is used unless you pick another (or none) in Karaoke settings → Score sound, where each can be listened to first.
- **Small song packs:** put packs of your own (`name.rtidx` + `name.rtpack`) in `RemoteTunes/MyPacks` and Karaoke reads them by itself, joined to the main pack. A song whose number is taken is left out, and the Karaoke screen says how many. The main pack is now 59,869 songs.
- **Guest page:** tapping Reserve now answers at once: the button says *Reserving…* then *Reserved ✓*, and the answer (or the reason it was refused, like the reservation limit) shows in a bar at the bottom of the screen wherever the page is scrolled, with a short buzz. "Your songs waiting: 2 of 3" is always shown above the results.
- **Waiting list on the TV:** the Karaoke tab shows what is singing and what waits; while a song plays, the next one is named at the top of the TV screen.

## 1.0.91 — Connect to my phone, from the TV

- **Connect to my phone:** the TV's waiting page lists the phones that have RemoteTunes open and awake; press OK on one and the phone connects to the TV by itself, no code. It works for a phone that has been connected to this TV once (with the four digits); otherwise the TV says so. A phone that is busy with another TV or asleep says so too.

## 1.0.90 — Karaoke from the TV

- **Karaoke from the TV's remote:** the TV's home screen has a *Karaoke* tab. Type a song number, a title or a singer (or tap *Type on the phone*), press OK on a song to sing it now, or the small button to reserve it. The phone keeps the songs and the waiting list and sends each song to the TV, which makes the sound and shows the words; when a song ends the next reserved one follows. Back on the TV goes back to the list. The videos of `RemoteTunes/BGV` play behind the words on the TV too, a different one with each song: the TV plays each from the phone as it goes (default), or keeps a copy (Karaoke settings > Send the videos to the TV) so later plays need no Wi-Fi. Both can be turned off there (Background videos on the TV).

## 1.0.89 — Party countdown and port

- **Countdown:** a big 3, 2, 1 on the party stage before each song starts (Settings > Countdown 3-2-1, on by default).
- **Guest page port:** choose the port of the guests' page in Settings (it applies the next time the party starts; a busy one is skipped).
- **Background videos:** with nothing playing, the picture changes on time; during a song it waits for the next one.

## 1.0.88 — Browse your library on the TV, a song pack for karaoke

- **The TV browses your library:** a *Library* tab with Playlists, Artists, Albums, Genres, Years, Folders, Favourites, Recent and All songs, all moved with the remote. A list starts with *Play all* and *Shuffle*; OK on a song plays from there; small buttons put a song next in the queue or at the end. Long lists load as you go. Back goes up one level.
- **Karaoke song pack:** thousands of karaoke songs in one pack (two files) instead of thousands of loose files, each with a song number. Put the pack in the folder `RemoteTunes/DATA` at the root of the phone and the Karaoke screen finds it by itself. Search works by title, artist or number.
- **Your own karaoke files:** put your `.kar` and `.mid` files in `RemoteTunes/MyKarMid`. When Karaoke opens, a song that is in the pack already is moved to `MyKarMid/rejected`; a new one gets the next free number and a proper name (`000123 - Title - Artist.kar`) and joins the library. These two folders are the only places Karaoke reads: choosing another folder for songs is gone. Karaoke needs *All files access* for this (it offers the switch when it is missing), and ↻ looks again.
- **Karaoke pause really pauses:** pause and play carried on from the start of the song because the sound engine reports a paused song as finished. A paused song is now kept where it was, and play continues from there.
- **Karaoke party:** the party button on the Karaoke screen opens a karaoke-box screen: the stage picture fills the screen, "Select a Song" and the number you type show in the middle, and a pink tab at the edge slides in the song keypad (KEY and TEMPO, RES, FIRST, LIST, BGV, PLAY/PAUSE, STOP). The host button slides in the Host Panel with the Queue and the Songs (search by title, artist or number, sorted by number, title or artist, a + to reserve), the Singers and the Settings. Invite shows the QR code and room code. Guests scan it (same Wi-Fi, no app needed), give their name, search and reserve songs, see who is singing and what is next, and can take their own songs out.
- **Karaoke menu and settings:** the icons of the Karaoke screen are in one ⋮ menu (party mode, invite, TV screen, sounds, look for songs again, settings). Settings has Start on Party Mode (on: opening Karaoke goes straight to the party screen), keep playing when locked, the sounds, and all the party rules; the same Settings is on the gear of the Host Panel inside the party.
- **Party extras:** a song reserved with nothing playing or waiting plays at once; a tap outside a panel closes it; typing a number while a song plays shows it (and its song) in the corner; the BGV videos can take turns (with each song, or every 30 seconds to 10 minutes); the numbers tapped are spoken from RemoteTunes/Vocal Numbers while nothing is playing or queued; the buttons hide after 5 seconds without a touch (set in Settings, or never) and a tap on the screen brings them back; what you reserve while a song plays is said at the top of the screen, and the now-playing and reserved lines at the top read "number - title - artist", and a long one scrolls to the end and back without shrinking; the song's name and artist show in the middle when it starts; "Now playing" comes and goes at the top, taking turns with the reserved songs; a timed BGV change waits for the next song; a seventh digit on the keypad pushes the first out (1234567 shows 234567).
- **Queue rules:** Fair queue (whoever has sung fewest goes first, so everyone gets a turn) or Normal queue (strictly in the order asked); a limit of songs one singer can have waiting, a cooldown after singing, no duplicates, and FIRST can be turned off.
- **Scores:** guests who are not singing give the singer 0 to 100 from their page; the song ends with the average, a title (PERFECT, AMAZING, GREAT JOB, NICE ONE, GOOD TRY, KEEP SINGING) and then the next song starts by itself. With no votes the app can give a score itself; scoring can be turned off.
- **Song keypad and reserved songs** (Karaoke > *Keypad*): type a song number (six digits, like on a karaoke machine) and see its title and artist. **RES** reserves it at the end of the list, **FIRST** plays it next, **LIST** shows the reserved songs (tap one to play it now, move it up, take it out), **PLAY** plays the typed song, or the first reserved one when no number is typed. Reserved songs play one after the other when a song ends, and the Next button goes to them. In the song list, ⋮ has *Reserve* and *Play next*. Numbers are the song pack's numbers.
- **Your own folders on the phone:** the app reads `RemoteTunes/BGV` (background videos, `.vob`, `.mpg` and the usual ones, folders inside too), `RemoteTunes/BGP` (background pictures) and `RemoteTunes/SF` (soundfonts) by itself. They are listed under *BGV videos…*, *BGP pictures…* (Behind the words) and in Karaoke > Sounds. *Other video…* and *Other picture…* still browse for extra ones.
- **Karaoke words:** a song that keeps its words twice, once as ordinary text and once as phonetic spelling for a singing synthesizer (like `mUWd`, `rAYt`), now shows the real words.
- **Tube-oke lists** are saved and opened with the app's own file browser, not Android's.

## 1.0.87 — A TV screen from the menu

- **Use this phone as a TV screen** is in the main menu now (it was only on the Karaoke screen).

## 1.0.86 — Crossfade on the computer, a compact list

- **In-sync with the phone:** the computer now fades between songs like the phone does, on Next, Previous and at the end of a song. It uses the phone's Crossfade setting.
- **Playing on the computer by itself:** the web page has its own setting, **⋮ > Crossfade**.
- **Compact song list on the web** (the usual view now): one line a song with title, artist, album and length. **Compact ☰** above the list switches back to **List**, with covers.
- **Tube-oke** (was *YouTube (test)*; Settings > *Name of the YouTube screen* renames it): a new line in the menu. Paste a video or playlist link, or search with your own free YouTube key; it plays in YouTube's own player. **Dim** darkens and locks the screen while it plays. It pauses when the screen goes off. It looks like the app's own Now Playing, with the video in the cover's place and the list as the queue; turn the phone sideways for full screen. It opens with what was on last, with shuffle and repeat as you left them. Search on YouTube's own site inside the app (no key needed): a tap on a video opens it in the player, and a playlist or channel being looked at can be saved as a list. Your own lists: **Add** puts the playing song in one, and *My lists* makes, renames, deletes, takes songs out and reorders them. Lists can be exported to a file and imported on another phone (the menu at the top). YouTube's player refuses to load some playlists: with a key, the app reads their songs itself (the first 200).
- **Karaoke resumes where it was paused:** pause and play no longer start the song over (also on a TV, and when the phone locks).
- **The full-screen lyrics keep the screen on** while they show.
- **TV screens fit the TV:** every TV screen is drawn inside a margin and scaled to fit, so a TV that cuts its edges no longer hides the end of a title, the time or the last line. The small "From localhost" line is gone.
- **New TV screens:** the music on a TV has its own now-playing screen (the cover over a blurred copy of itself, big buttons for the remote, pills for *Lyrics*, *Queue* and *Dark mode*) in the colours of the skin you chose on the phone; the queue card shows what follows and OK plays a song. With nothing playing, the TV shows a home screen with rows of your Tube-oke lists, playlists and recent songs, and a search you can type on the TV or on the phone.
- **Tube-oke on the TV:** a Tube-oke list plays on the TV itself (pick it on the TV, or on the phone: Tube-oke > ⋮ > *Play a list on the TV*).
- **The bitrate under the seek bar** is right for MP3s with a variable bitrate: it showed 64 kbps for songs that average 220.
- **The phone's web page** now always has a line to the online page in its ⋮, also when you typed the address yourself.

## 1.0.85 — Covers in the web lyrics queue

- **Web:** the queue on the full-screen lyrics now shows each song's cover. It is now the same list as the phone's.

## 1.0.84 — A TV that is not dropped by a locked phone

- A short break between the phone and the TV (the phone locked, a Wi-Fi hiccup) no longer ends it: the TV plays on and shows *Looking for the phone…*, and the phone reconnects by itself. Pause and play carry on where they were, not from the beginning.
- Back on the TV, or another phone taking the TV, still ends it at once. Both the phone and the TV need this version.

## 1.0.83 — Where should the music play, on the phone too

- **Phone:** the *This phone* button at the top is now an icon that asks *Where should the music play?*: This phone, A computer, A TV or Another phone, and a switch *Let others control this phone*.
- **Web page:** the ⋮ and song panel buttons now sit against the right edge.
- **Web pages:** *Where should the music play?* has the same icon rows, and is now a small icon at the top (a phone, a speaker or a computer). Point at it to read where it plays.
- After **Next** with crossfade on, the computer no longer jumps back to the start for a moment.
- If the phone's song clock ever stops while it plays, the computer now plays on instead of being pulled back every few seconds, and Settings > Diagnostics records it.

## 1.0.82 — Where should the music play?
- **One question on both web pages:** the button at the top says *Playing on: ...* and offers the same three ways: **On the phone** (the page is only the remote), **On this computer, in-sync with the phone** (same queue, buttons work on both) and **On this computer, standalone** (songs from the *Phone*, the *Cloud* or *Files on this computer*). It replaces the old switches and the *Play on this computer* button.
- **The page your phone serves can do all three too:** it can be only the remote, and it can play your Cloud Library (the phone reads the list, so nothing to set up).
- The page asks the first time and remembers; tick *Ask me every time* if you like. A choice that cannot be had is greyed out and says why.

## 1.0.81 — The computer follows the phone
- **Play on a computer, now in step with the phone:** the phone stays the player and the computer is its speaker. One queue and one position: play, pause, skip and seek from the phone, its lock screen or the web page. It plays on with the phone locked.
- **A switch on the web page:** *In-sync with the phone* (the new way) or *Standalone* (the computer picks and plays by itself, as before).
- **If the computer goes away** (tab closed, asleep, Wi-Fi lost) the phone pauses instead of starting to play out loud.
- **Web player, a calmer top bar:** when controlling a phone, its name is one button (*Ambience sounds*, *Disconnect*) and the rest is under ⋮ with words (*Cloud Library*, *Colors*).
- **Play on this computer:** on the web page, while controlling your phone, one button moves the sound to that computer, in the same tab and with nothing to type (same Wi-Fi). **Play on the phone** there takes it back, still playing. The phone can switch its side on by itself; *Play on a computer* has a switch for that.
- **Missing covers:** a cover the phone could show but could not shrink for another screen now reaches the computer, the TV and the other phone.

## 1.0.80 — Equalizer fixes, TV updates, one song menu
- **Songs play again on phones that refused the equalizer:** on some phones every song failed to load with the equalizer on, and the crossfade retried over and over. The equalizer is now set up only after a song is loaded, and a fade that fails is not tried again for that song.
- **Studio engine, a new equalizer:** the old one was rough and barely worked. It is replaced with eight proper filters. The extra *Equalizer on the studio engine* switch is gone: the one equalizer switch does it. What the studio engine cannot do is marked on the page.
- **Studio engine:** the visualizer works with it (no microphone needed), and internet songs play (they are downloaded first; radio stations cannot).
- **The TV can play the phone's music:** it said *This TV cannot play music from the phone*.
- **Update on the TV:** the TV's waiting page has a button that checks, downloads and installs the new version with the remote. (The TV needs this version put on it by hand once.)
- **Karaoke pauses when the phone is locked** (Settings > *Karaoke keeps playing when locked* for the old way; with a TV it plays on).
- **Play your phone's songs on a computer:** Menu > *Play on a computer* shows an address and six digits. Open the address in Chrome or Edge on the same Wi-Fi, type the digits, and the web player there plays the phone's library. It keeps going with the phone locked (a notification shows while it is on). The app is about 8 MB bigger for this.
- **A calmer Now Playing:** the row is favorite, shuffle, repeat, volume and ⋮. *Sleep timer*, *Visualizer*, *Play on a TV*, *Playback speed* and *Edit info* are in the ⋮; a running sleep timer or a TV that is playing gets its own button until it is off.
- **A linked TV and a locked phone:** the app now stays running properly while linked (a notification shows). This may fix the TV dropping when the phone is locked.
- **The same song menu everywhere:** *Edit info*, *Mark as audiobook* and *Remove from library* are now in search results, folders and the queue too.
- **Diagnostics** is on the first page of Settings.
- **A queue opens at the song playing**, wherever it is shown.
- **Web player:** a playlist on the left wears the cover of its first song; the four covers at the top are square, in one rounded picture; Cloud Library keys can be filled in from a text file.

## 1.0.77 — Web skins, a collage cover
- **A phone used as the TV screen can be left again:** the Back button on the page crashed the app and the phone's back did nothing; both go back to the karaoke list now. The waiting page also shrinks to fit a phone, so the code is seen.
- **The TV stays connected when the phone is locked:** while a TV is linked, the phone keeps its processor and Wi-Fi awake, so locking the screen no longer drops the TV.
- **A 32-bit APK too:** each release now has an APK for 32-bit devices (many TVs) as well as the 64-bit one; phones update with the matching file by themselves. It also installs on older Android (6 and up) so an old TV box such as the Mi Box can run the TV screen; on a phone nothing changes (the phone features need Android 10).
- **Web player, skins:** a palette button in the top bar lists the app's skins (Midnight, Ember, Forest, Rose, Pure black, Mono...); the page changes at once and keeps your choice in the browser.
- **Web player, the picture at the top of All songs and of a playlist** is now four covers put together in a square (the first four different albums; fewer albums fill it by going round).
- **Help, trying the TV mode:** the guide (Menu > Help) has a short testing list for TV mode, with two phones or on a real TV.
- **A phone can be the TV screen** (to try the TV mode without a TV): Karaoke > the TV button in the top bar.

## 1.0.76 — Play music on the TV
- **Cast the player's music to a TV:** Now Playing has a cast button (next to the volume). Choose the TV (same Wi-Fi, RemoteTunes open on it; the four digits once), and the song plays on the TV with the cover, the title and the artist very large and the time. The phone stays the controller: its buttons, queue, seek and shuffle work as usual, its own speaker is silent, and the TV's remote asks the phone (play/pause, next, previous, 10 s). Tap the button again, or turn the TV off: the music comes back to the phone. Internet and Cloud Library songs go too (the TV fetches them itself). The words are shown big beside the cover when the song has them, and the next song is got ready on the TV so the change is quick.

## 1.0.75 — Full-screen lyrics: your choice of parts
- **Player buttons on the full-screen lyrics:** previous, play/pause and next are in the bar (player and karaoke; karaoke always shows previous and next).
- **Choose what the full-screen lyrics show:** Settings > *What the full-screen lyrics show*, one switch per part (player buttons, song name, song list, background button, jump button, extra controls, song name at the start, cover art and title), separately for the phone upright and sideways.
- **Cover art and title** at the top of the upright full-screen lyrics (sideways: small, at the corner).
- The new full-screen lyrics are now **on by default** upright too.
- **Edit the title and artist of a karaoke song:** in the karaoke list, ⋮ > *Edit title and artist*. It is written into the .kar or .mid file itself (the music and the words are not touched), and shows in the player.
- **Player, full-screen lyrics held upright:** the queue (the button that slides it in from the right) is there too, and its songs now show their album art (upright and sideways). The cover header is the old one: the small cover on the left, the song name and the artist beside it.
- **Karaoke on a TV:** install RemoteTunes on an Android TV (it opens by itself as a TV screen, run with the TV's remote). On the phone, in the karaoke player tap the TV button, choose the TV, type the four digits shown on it (once). The words show very large on the TV, the TV plays the sound, and the phone keeps the controls. The TV's remote works too: any arrow brings the buttons (play, 10 s back/forward, next/previous song, speed, key), the media keys always work, Back hides them. Tap the button again to play on the phone again. No screen casting.
- **Web, shuffle play:** it always began with the first song of the list; it now begins with any song.
- **Karaoke, two lines:** the lines now scroll up one at a time: when the second line is sung, it moves up and the next line appears under it.

## 1.0.74 — Karaoke bar fix
- **Karaoke bar peeking at the bottom:** when hidden, the bar (it has speed and key rows) still showed its top edge over the two lines; it now hides completely.

## 1.0.73 — Karaoke title and lists, tidier inside
- **Karaoke shows the song's name at the start:** the title big, the artist under it, for the first seconds.
- **Karaoke lists mark the song that is playing** (the songs list, the playlist pages, and the list inside the player, which also opens scrolled to it).
- **Sideways player, lyrics background:** the button to choose a picture or a video was missing there; it is back (and it is in the upright full-screen lyrics too).
- **Karaoke, upright, two lines at the bottom:** the bar that slides up no longer covers the words (they rise above it), and its buttons fit a narrow phone.
- **Inside:** the repeated code was merged (one follower for the lyrics words and clock, one set of size/time/date words, one name window, one night screen, one upload keys window), and code nothing used was removed. Nothing should look different; if something does, tell me. See docs/25.

## 1.0.72 — Lyrics backgrounds, Studio engine crossfade, offline web player
- **Lyrics background, fit and move:** the whole picture or video is shown with a **frame in the shape of the screen** over it: what is inside the frame is what will be seen, the rest is darkened. Drag the frame to move it, pinch or drag a corner to zoom, *Fill the screen*, *Show it whole*, *Reset*, and *Preview* to see the result with the words.
- **Upright and sideways can have their own background** (a switch in the background window, on by default; until you choose one upright it shows the same as sideways). Karaoke and the lyrics of Now Playing, on the phone and on the web.
- **Jump to a line with a double tap** (a single tap brings the bar up). The button in the bar goes round three ways: double tap, single tap, off. A long press brings the bar up in every case.
- **The player and the karaoke have their own backgrounds** (each with an upright and a sideways one). The player shows the karaoke one until you choose its own.
- **Choose a picture or video** for the background now works in the player's full-screen lyrics too (sideways and upright), not only in karaoke.
- **Full-screen lyrics follow the phone when it is turned**, upright or sideways, live.
- **Web player, offline: upload a song to the cloud.** The song menu has *Upload to the cloud…*: the same review as the online page, filled with the details and cover you edited here, then the same upload (the file is read in slices as it goes up).
- **Upright full-screen lyrics of Now Playing** keep the old view, with the album art and the title (Settings > Lyrics and online > *New full-screen lyrics when upright* to use the new one there too). Sideways uses the new view.
- **Long lines** of lyrics are no longer cut with "…": they wrap to as many lines as they need.
- **The video background carries on** when the lyrics go full screen or back, instead of starting again.
- **Studio engine:** **Crossfade now works** with it (Settings > Crossfade): the next song rises as the one playing falls, also when you press Next. It did nothing before.
- **Studio engine:** if the sound of a song stops without the app being told it ended, the next song now starts after a second instead of the player staying silent.
- **Web player, offline files** now read the tags and covers of MP3, FLAC and M4A, remember your folder (Chrome and Edge) so it opens again next visit, and edit songs and covers (kept in the browser; the files are never touched).

## 1.0.71 — New full-screen lyrics, web player offline
- **Full-screen lyrics of Now Playing** now use the same screen as karaoke: a moving background, a picture or a video, the whole song scrolling or two lines at the bottom, and *Fit and move*. A tap on a line jumps the song. Words with no times are spread over the song with a note. Settings > Lyrics and online > *New full-screen lyrics* switches back to the old view if you prefer it.
- **Full-screen lyrics bar** is shorter: full screen on the left, play/previous/next in the middle, queue and background on the right, all in one row, with the song title centred in a small line above.
- **Web player, offline:** a switch at the top, **Online / Offline files**. Offline plays songs or a whole folder from this computer, with no cloud and no keys, in the same studio. Nothing is uploaded.

## 1.0.70 — Editing cloud songs
- **Edit info** of a cloud song now also changes its **cover**: pick a JPG or PNG, see it, and give it to the other songs of the album too if you like. The same window on the phone and in the web player.
- **Web player:** cloud songs can be edited (the ⋮ of a song, or the menu of the song playing: *Edit details and cover…*). It needs your R2 keys saved in that browser.

## 1.0.69 — Web player polish, karaoke playlists, plain release notes
- **What's new** now lists what changed right here, in plain words, instead of links to GitHub.
- **Web player:** it opens on its own player (your cloud songs) and the switch at the top changes to controlling a phone. A song now goes on to the next one when it ends. The full-screen lyrics move with the song. *Upload songs* is in the cloud studio. The song panel on the right has the cover, the heart, a menu (add to a playlist or the queue, go to the artist or the album), the lyrics preview, About the artist and Next in the queue, with the Now playing, Lyrics and Queue tabs kept. The bar along the bottom is a little shorter.
- **Karaoke:** playlists (make them from the ⋮ of a song, play one after the other, shuffle, drag to reorder, rename, delete), previous and next song buttons, and a volume slider (louder than before).
- **Lyrics:** the words scroll up smoothly as they are sung and the line just sung stays in view, on the karaoke screen, the full screen, the sideways player and the full-screen lyrics of Now Playing.
- **Karaoke background:** two ways to show the words (the whole song scrolling, or **two lines at the bottom** with only a band behind them dark, so a picture or video can be watched), and **Fit and move the picture**: a preview where you pinch to zoom and drag to move your picture or video, fill the screen, show it whole, or reset it.
- **Studio engine:** if a song cannot be loaded because the sound device was taken (for example after karaoke), the engine starts again and tries once more.
- The real error behind *Something went wrong* is kept in Settings > Diagnostics, so it can be sent when it happens.

## 1.0.68 — Karaoke full screen, sideways Now Playing, more soundfonts
- **Karaoke:** a full-screen view with only the words over moving colours, a picture or a video, a bar on tap, and a list of songs that slides in.
- **Sideways Now Playing:** turn the phone on its side on Now Playing: the cover on the left, the controls on the right, and the lyrics can replace the cover or fill the screen. A setting and a button on the cover.
- **Soundfonts:** FluidR3 GM (compact and full stereo) and MuseScore General can be downloaded in the karaoke Sounds sheet; the MuseScore download works on phones that refused the secure connection before.
- **Web:** the studio (library, songs and the song playing in three panels you can resize) can play your Cloud Library in the browser.

## 1.0.67 — Web studio
- The web page shows a three-panel studio in a wide window: your library on the left, the songs in the middle, the song playing on the right, the controls along the bottom. Panels can be dragged wider or narrower and are remembered.
- *Play here* plays your Cloud Library in the browser; *Control phone* controls the Player as before.

## 1.0.66 — Karaoke player
- Play `.kar` and `.mid` songs with the words shown, lit word by word as they are sung. Speed and key can be changed. GeneralUser GS comes with the app.

## 1.0.65 — Pinch on SBG sessions
- Pinching changes how many cards and tiles are in a row on the SBG sessions page, the same setting as for the sounds.

## 1.0.64 — SBG sessions as cards
- Groups are cards that open a page of tiles like the sounds; three views (cards, tiles, list); selecting several to change their picture or delete; changing the order of the groups and sessions; play and stop buttons that always show their icon.

## 1.0.63 — More SBG files read
- More of SBaGen's files can be imported (a single line, times after midnight, other time forms), up to 12 hours, and files with the same title no longer overwrite each other.

## 1.0.62 — SBG sessions tidy-up
- A picture for each session and group, a marker on the one that plays, a wider *About this file*, and import and delete in a three-dots menu (Delete all asks first).

## 1.0.61 — SBG sessions
- Import `.sbg` files (a folder or files) and play them as they are made, on a page of their own: groups, search, play, stop, a short preview, About this file, delete.

## 1.0.58–1.0.60 — Journeys
- Binaural, isochronic and Solfeggio journeys that change over time: ready-made ones, ones by feeling, and your own with the builder; a Preview button; music or a sound underneath that you can change; live or made as a file.

## 1.0.54–1.0.57 — Studio engine
- An experimental engine with a real room reverb, bass boost, equalizer, limiter and compressor, chosen in Settings. Several fixes in these versions: songs that would not play, the equalizer saying it was not available, the bass boost distorting, and an unwanted sound.

## 1.0.50–1.0.53 — Ambience from the web, volume steps
- The Ambience settings window and volume steps. Ambience can be controlled from the web page, with its pictures and background. Remote loudest-allowed level and bedtime; measured Replay Gain.

## Earlier
- 0.2 to 1.0.49: updates and gapless play, lyrics, folders, the lock screen and tag editor, crossfade and the equalizer, the menu and skins, the guide inside the app, the Online Library, skips and most played, backup and restore, audiobooks and tag cleanup, Ambience and the Cloud Library, and a great deal else.
