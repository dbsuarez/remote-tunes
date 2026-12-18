# Share songs and extras with a phone nearby — design

Date: 2026-12-18. Approved approach: nearby first, the internet later on the same screen.

## Why

The owner gives the app (APK) to family and friends. Everything else the app plays (the song pack, extra packs, sound fonts,
background videos and pictures, fonts, party sounds, spoken numbers) is about 3 GB in RemoteTunes on the owner's phone, and
today it gets to another phone only by hand (a zip, a cable). It should be as easy as scanning a code: the first time, and
again later for what is new ("copying and updating"). It is treated as a production app: the person getting the files does not
know about folders.

## Goals

- **On the owner's phone:** *Share songs and extras* shows a QR code (and the address in words, for a phone that cannot scan).
- **On the other phone:** *Get songs and extras* → *Scan the QR*. It shows what the sharing phone has, by kind, with the size
  of what is missing: *Songs 611 MB*, *Sound fonts 787 MB*, *Videos 1.5 GB*… each ticked or not (videos not ticked at first:
  they are big). *Get them* copies, with progress, the screen kept on, and a Stop.
- **Updating:** scanning again later fetches only what is new or changed ("12 new files, 3 MB"); when nothing is, it says so.
- A copy that stops (Wi-Fi drops, the app closes) goes on from where it was next time; nothing half-copied is ever used.
- Not on Wi-Fi: a warning before a big copy (the two phones are normally on the same Wi-Fi or one's hotspot).
- **First start** of the app with no songs: a card on Karaoke's screen, *Get songs and extras from a phone nearby*.

## Non-goals (for now)

- The internet (the owner's R2 or another store): a second button on the same screen later, using the same list of files.
- Sending to many phones at once (each phone scans and copies; the sharing phone can serve a few at a time anyway).
- The owner's own private things: Logs, Party photos, updates, Songbooks (PDFs made for printing) are never shared.

## Anti-goals

- No file is ever deleted or replaced on the receiving phone unless the sharing phone has a newer one of the same name.
- Nothing that is not the owner's choice to share (party photos, logs, settings, the admin lock) goes along.
- No address on the internet: the QR only works on the same network, and only with its key, while the share screen is open.

## How it works

- **The sharing phone** runs the copy server the TV copy already uses (`TvCopyServer`, a random key), plus a list of what it
  hands out: each file's path from RemoteTunes, size and last-changed time. The QR holds `http://ip:port`, the key and the
  phone's name. The server stops when the share screen closes.
- **What is shared:** DATA, MyPacks, MyKarMid, SF, BGV, BGP, Fonts, Sounds, Vocal Numbers (the TV copy's folders plus SF).
- **The receiving phone** fetches the list, compares it with its own RemoteTunes and copies what is missing or different with
  the TV copy's copier (`TvCopier`: `.part` files, resume by range, three tries, progress).
- **Changed or not:** a file is the same when its size and its last-changed time match. After a file is copied, its
  last-changed time is set to the sharing phone's, so the next look compares like with like. (The TV copy compares size only;
  it gets the same rule.) A song pack's list (`.rtidx`) is copied after its pack (as the TV copy and the zip do), so a pack is
  never read half-new.
- **Kinds shown** (folder → name): DATA *Songs*, MyPacks *Extra song packs*, MyKarMid *Your own songs*, SF *Sound fonts*,
  BGV *Background videos*, BGP *Background pictures*, Fonts *Fonts for the words*, Sounds *Party sounds*, Vocal Numbers
  *Spoken numbers*. A kind with nothing missing shows *Up to date*.
- **After a copy:** the song library is read again (as after a zip), so the new songs are there at once.

## Approaches considered

- **A. The TV copy's server and copier, phone to phone (chosen):** already built and tried on the Mi Box, resumes, needs no
  internet. Costs: the phones must be on the same network.
- **B. One big zip file sent by any app (Messenger, Bluetooth):** already possible (karaoke zip import), but 3 GB through
  a chat app fails or is cut down, and updates mean a new zip.
- **C. Android's Nearby Share / Quick Share:** no updating, the person handles files by hand, and many phones lack it.

## Checks (my calls, from reading it as the builder)

- **Room:** before copying, the receiving phone checks its free space against what it will fetch and says how much is
  missing (the TV copy does this already).
- **Permission:** both phones need the app's access to all files (it asks the same way as for the song folders).
- **A phone that will not take a last-changed time** (some Android versions refuse to set it): that file is then compared by
  size only, as the TV copy does now; it is logged, not shown.

## Left to the builder

- Where *Share songs and extras* and *Get songs and extras* sit in the menus (near the TV copy and the zip import).
- The exact look of the progress (reuse the app's progress dialog, as the setlists do).
- How many phones may copy from one share at once (a few is enough).
