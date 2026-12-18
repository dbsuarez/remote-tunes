# Get songs and extras from the internet (MEGA) — design

Date: 2026-12-18. Follows docs/superpowers/specs/2026-12-18-share-nearby-design.md (same screen, same kinds, same rules).

## Why

Family and friends who are not near the owner get the app's songs and extras (now 1.33 GB) and, later, what is new, without
touching files. The owner keeps them in a MEGA folder (free; the office network blocks Cloudflare R2, so not R2) and sends the
folder's link once. Checked 2026-12-18 with a read-only script: MEGA's public-folder interface lists the owner's folder (79
files) and a downloaded file decrypts to the original bytes.

## Goals

- *Get songs and extras* gets a second way: **From the internet**: *Paste the link* (the app reads the MEGA folder link from the
  clipboard, or it is typed). The same kinds list follows (sizes, videos not ticked, *Get them*), the same progress card.
- The link is kept on the phone; afterwards the screen offers **Check for updates** (no pasting again); *Forget the link*.
- Updating fetches only what the owner added or replaced in MEGA.
- Not on Wi-Fi: a warning with the size before copying (*This uses mobile data: 1.2 GB.*) — the warning the nearby design left
  out applies here.
- MEGA's free download limit (a few GB per few hours per connection): the copy stops with *MEGA's free download limit is reached
  for now. What came is kept; try again in a few hours.* and the next try goes on from there.

## Non-goals

- Uploading from the app (the owner uses MEGA's own app or website).
- Other stores (GitHub, Drive). A store is one small part (list + download) so another can be added later.
- Showing what is in MEGA that is not one of the nine kinds (it is left out).

## Anti-goals

- The link is a key to the owner's files: never in the code, the repo, logs (logged as *a MEGA link*), or a Send-log file.
- Nothing on the phone is deleted; a file is replaced only by MEGA's file of the same place when it changed (below).
- No file the app has built in is downloaded as a loose file (the old Score and Applause sounds).

## How it works

- **The folder:** the link `https://mega.nz/folder/<id>#<key>`. The list: MEGA's `f` request for the folder; each node's key is
  decrypted with the folder key (AES-ECB) — a node can carry several keys (`handle:key/handle:key`; files added after the
  folder was shared do): the one of the shared folder's own handle (the first node of the list) is used — its name from its attributes (AES-CBC, `MEGA{"n":…}`). The top folder's own name
  (`RemoteTunes`) is left out of each path, so `RemoteTunes/DATA/songs.rtpack` goes to `DATA/songs.rtpack`; old `Score` and
  `Applause` go to `Sounds` (as a karaoke zip does).
- **A file:** MEGA's `g` request gives an address; the bytes are fetched (with a range to go on from a `.part`) and decrypted
  (AES-128-CTR, the counter moved to the range's start), written to `.part`, then put in place — as the nearby copy does.
- **Changed or not:** MEGA gives each file its upload time, not the time on the owner's phone, so the time on this phone cannot
  be compared. The app keeps a small record of what it took from MEGA (path → MEGA's time). A file is fetched when it is not
  here, when its size differs, or when the record has another MEGA time for it (the owner replaced it). A file here of the same
  size and not in the record (it came nearby, or by hand) counts as the same and is recorded.
- **Built-in sounds:** a downloaded sound whose bytes are one of the app's built-in sources is deleted at once and recorded, so it
  is not fetched again.
- **Where it runs:** the decryption runs off the screen's thread (a 637 MB pack must not freeze the screen). Speed is checked on
  the X695 before it ships: if it is too slow in Dart, the decryption moves to Android's own (Kotlin) code.

## Approaches considered

- **A. The app talks to MEGA itself (chosen):** no other app, works with the link alone. Costs: MEGA's interface is not
  documented for this use and may change (the app then says it cannot read the folder; the nearby way still works).
- **B. The person installs MEGA's app and downloads by hand, then *Add karaoke files*:** works today, but they handle files
  and folders and must zip them — what this is meant to end.
- **C. A private GitHub repo:** more stable, but the owner has to make releases with a tool; the owner chose MEGA.

## For the owner (before trying it)

- In MEGA, replace the old **Applause** and **Score** folders with a **Sounds** folder holding only your own sounds (the KS5
  fanfares and the two .wav files), or none: the app has its own now.
- Send the folder link only to family and friends; it can be replaced in MEGA (a new link) if it goes further.

## Left to the builder

- The exact words of the screen; where *Forget the link* sits.
- How the Wi-Fi check is made (the phone's network names, as `localIpv4Addresses` already sorts them).
