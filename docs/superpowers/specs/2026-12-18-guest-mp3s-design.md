# MP3s for the guests at a party — design (built in 1.0.164)

Date: 2026-12-18. The owner's idea. Built 2026-12-21: see docs/superpowers/plans/2026-12-21-party-mp3s.md (the folder is
`MP3s`; every device reads RemoteTunes/MP3s, phones and tablets add the Library; a TV plays its own copy or the phone's).

## What

- The guest page has three tabs: **Party**, **Songs**, **Sounds**. Add a fourth, **MP3s**: a search of the player's music library (the songs of the Music part of the app, mp3 and the rest), with *Reserve*, like Songs.
- On the **TV's own party** too (guests' phones on the TV's guest page; the TV's own search if it has one for songs).
- The tab shows only when the player's library has songs; otherwise it is hidden.
- The karaoke search stays as it is: no mp3s in it.

## How an MP3 plays at a party

- It plays in its turn in the queue, with the karaoke background (BGV or picture) behind, because it is nice to look at.
- **Lyrics:** the player's own lyrics for the song:
  - timed (synced): shown the way karaoke words are shown (the two rows, scrolling with the song);
  - not timed: not shown (don't bother);
  - none: nothing shown.
- **All karaoke-only features are off** for it: instrumental timer (ring), countdown dots or 3-2-1, score, drum roll, cheer sounds, confetti, melody guide, key and speed memory, and anything else that only makes sense for a karaoke song. The title card (name, artist, singer) and the call for the next singer can stay; check each against a real machine.

## Why

The owner wants guests to put on ordinary songs at a party and have them play with the karaoke background and their lyrics. It isn't for singing and scoring.

## Notes for the builder

- The guest page is `lib/features/karaoke/party_page.dart` (the tabs), served by `party_server.dart`; the TV's party is `lib/features/tv/tv_party.dart`.
- The player's library and its synced lyrics live in the Music part (`lib/features/music/`, lyrics in the player). The Karaoke screen already reads the library through `KaraokeLibraryScreen.librarySongs`/`playMusic`, which shows how to get the list.
- **Where the MP3s come from (the owner, 2026-12-18):** the owner supplies them and copies them to the TV / Mi Box by hand; family and friends put their own on their phones. (Superseded below: they also come from MEGA.) Each device's MP3s tab shows that device's own library: on the TV, the music files on the TV itself (find where the TV's player looks for them).
- YouTube songs at a party already play without score; follow how they switch the karaoke features off.
- Queue entries need a kind (karaoke song, YouTube, MP3) wherever they are saved, shown on the TV or sent to guests.

## MP3s from MEGA too — DECIDED (the owner, 2026-12-18): in the same folder

The owner put the MP3s inside the app's own MEGA folder (RemoteTunes, the built-in link), so the TV, family and friends get them
from there like the songs. (Check the folder's exact name in MEGA when building, e.g. `MP3s`, and use it as the kind.) The app
of today (1.0.163) leaves a folder it does not know out, so nothing breaks before this is built. The notes below were written
before the decision; the second-folder suggestion is dropped.


- A **Music** folder in MEGA becomes a tenth kind (`shareKinds`: `Music` → *Music*), unticked by default like the videos, landing in
  RemoteTunes/Music; the player's library also looks there, so the songs are in the player and in the guests' MP3s tab (phone and TV).
  Nearby share could carry it the same way.
- Weigh first: the karaoke folder's link is in the public APK, so music there is open to anyone; commercial MP3s are what gets a
  folder taken down (and the songs with it). Suggested: a **second MEGA folder only for music**, not built in, its link pasted by
  family (*Use another link* already exists, but then one device follows one folder: the Get screen would need two links, songs
  and music). Also MEGA's free download limit with big music folders.
