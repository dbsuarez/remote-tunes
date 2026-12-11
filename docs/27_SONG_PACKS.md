# Karaoke song packs

The songs are not loose files: they are in packs of our own format (`name.rtidx` lists the songs, `name.rtpack` holds them squeezed and scrambled). The format and key are ours; nothing in a pack carries another product's name.

## Where the app reads them
| Folder on the phone | What |
|---|---|
| `RemoteTunes/DATA` | the main pack: `songs.rtidx` + `songs.rtpack` |
| `RemoteTunes/MyPacks` | small packs of your own: any `name.rtidx` with `name.rtpack` beside it, folders inside too. Read each time Karaoke opens, joined to the main pack |
| `RemoteTunes/MyKarMid` | loose `.mid` / `.kar` files: numbered and renamed by the app (after the highest pack number) |

Song numbers are six digits and must be unique across all packs. When a small pack has a number the main pack (or an earlier small pack, by path) already has, that song is left out and Karaoke says how many.

## Making a pack
- A folder of files named `NNNNNN - Title - Artist.mid` (or `.kar`). The number is the song number.
- `tool\rebuild_pack.cmd` (or `.ps1`): builds `songs.rtidx` + `songs.rtpack` from `E:\temp\songbook_src` into `E:\temp\songpack_new`, reads some songs back to check, and with `-Push` copies it to the phone (`RemoteTunes/DATA`). A small pack: `-Source D:\party -Name party -Push` (goes to `RemoteTunes/MyPacks`). Give it numbers the main pack does not use (the main pack ends at 111871).
- `tool\make_songbook.cmd` (or `.ps1`): the printed songbook, `songbook_by_title.pdf` and `songbook_by_artist.pdf` (three columns, a yellow number cell, a purple band for each letter, bookmarks). Only the file names are read.
- Copies of all of these are in `E:\temp\songbook_src` (they find the project at `D:\Development\remote_tunes`).
- `tool\merge_songbook.py`: how the current set was put together (main folder keeps its numbers, other sources are added without duplicates from 100000).

## Not read: the Shub Container Editor's own files
`shubidx` + `shubblob` records have the same layout as LaSing's `songs.idx` + `songs.dat` (`MKMD`, size, packed length, deflate, AES-256-CBC) but the editor writes them with a different key, so the app cannot read them. Use the editor's *Extract checked -> .mid* and build the pack from the folder.

## Giving the karaoke files to a friend
`tool\make_karaoke_zips.ps1` makes `karaoke_basic.zip`, `karaoke_videos.zip` and `karaoke_soundfonts.zip` from `E:\temp\RemoteTunes` into `E:\temp\RemoteTunes zips` (`-Dlc dlc_02`: one small pack alone). In the app: Karaoke > menu > *Add karaoke files* (`karaoke_zip.dart`). Files that are already on the phone are never replaced.
