# RemoteTunes: audit

Written 2026-12-10, at v1.0.96 plus the TV changes that are not committed yet. Nothing was fixed while writing this.

**Since then (for v1.0.97):** A1 to A6 and A9 are fixed, and the two build folders are git-ignored. A1 and A5 still need a try on real devices.
Also done: A7, B1 to B4, C4 to C7, the send-log button (E2), the old-Android comment and the stale docs. **B5 is left as it is:** when GitHub's
own limit is reached the update is found another way, which has no checksum; refusing it would stop updates, and Android checks the
signature anyway. The packages wait until 1.0.97 has been tried.

**How to read it.** *Confirmed* means the code path was read from start to end and the fault is there. *Likely* means the code
points that way but only a real device can prove it. Nothing here was reproduced on a phone or TV.

**How deep it went.** Read closely: the karaoke party, the TV link, the YouTube player, the Android manifest, the release setup.
Looked at by searching and counting only: Ambience, Cloud, Backup, Insights, group play, the web studio. A clean bill for those is
not implied.

## Health

| What | Now |
|---|---|
| Analyzer (`lib`, `test`, `tool`) | No issues |
| Tests | 2,818, all pass |
| App code / test code | about 96,000 / 53,000 lines |
| Passwords or keys found in git | None (searched by common key patterns; the local key files are git-ignored) |
| Phone checklist ([19](19_PHONE_TEST_CHECKLIST.md)) | 98 ticked, 243 not |

The code is in good shape. The weak spot is the last row: features are built much faster than they are tried on real devices, and
the bugs below are mostly the kind that automatic tests do not see (a TV, a slow web page, two things at once).

## Do these first

| # | What | Sure? | Size |
|---|---|---|---|
| 1 | YouTube list lost if the TV asks before the page is ready | Likely cause of the Mi Box problem | Small |
| 2 | Connecting or losing a TV in the middle of a party song | Confirmed | Medium |
| 3 | Leaving the party leaves the TV connected | Confirmed | Small |
| 4 | Two quick starts can run two songs at once | Confirmed | Small |
| 5 | RemoteTunes offers to open every kind of file | Confirmed | Small |
| 6 | "Home first" change also affects Play on a computer | Confirmed | Small |
| 7 | Song details edited while playing do not reach the queue or the TV | Confirmed | Small |

## A. Bugs

### A1. The Mi Box shows only the YouTube logo *(likely)*
[youtube_player.dart](../lib/features/youtube/youtube_player.dart), `load()`. The app tells the web page "play this list" and tries
again only if that gives an error. On Android a page that is not ready yet **gives no error**: the order is simply lost, and the
app believes it worked. The TV screen gives the order the instant it opens, so it is the place most likely to be too early. The
result would be exactly what the photo shows: a ready player with nothing in it.

*What speaks against it:* the phone uses the same code and Tube-oke works there. A slow box makes the gap longer, but that is not proof.

**Fix:** keep the request in the app and send it when the page says it is ready (it already knows; it just does not tell the app).
Worth doing even if the Mi Box has another problem as well. The uncommitted "YouTube did not start" message then shows what is left.

### A2. Connecting or losing a TV in the middle of a party song *(confirmed)*
[party_stage.dart](../lib/features/karaoke/party_stage.dart), `_toTv` and `_teardown`. The song keeps the sound it started with,
but Stop and "next song" talk to the *new* one.
- Connect a TV during a song, then press Stop: the TV is told to stop, the phone is not. The phone can go on playing under the next song.
- The TV goes away during a song: the app keeps reading the TV's last answer, so the song never ends and the party waits until someone presses Stop.

**Fix:** a song stops on the sound it started on; when the TV is lost, end the song and go on.

### A3. Leaving the party leaves the TV connected *(confirmed)*
Same file, `dispose`. The TV is let go only if a song is being sung. Leave from the select screen and the link stays open, with the
song list possibly left on the TV. **Fix:** let the TV go whether or not there is a song.

### A4. Two quick starts can run two songs at once *(confirmed)*
Same file, `_startSong`. Nothing stops a second start while the first is still opening its file. A double tap on Play with two
songs waiting can do it: both are taken out of the queue and the first may go on unheard-of in the background.
**Fix:** ignore or queue a start while one is under way.

### A5. RemoteTunes offers to open every kind of file *(confirmed)*
[AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml), the third "open with" filter (added in 1.0.94 for `.kar`).
Android ignores the file-ending rules when no host is given, so the filter means "any file". RemoteTunes will be listed for PDFs,
photos and so on. **Fix:** add a host, and test that `.kar` still opens from your file manager.

### A6. The uncommitted "Home first" change reaches too far *(confirmed)*
[tv_cast_controller.dart](../lib/features/tv/tv_cast_controller.dart), `_greeted`. *Play on a computer* uses the same code. A
computer that connects while the phone is paused would no longer be given the paused song. There is also no test for it.
**Fix before committing:** make it apply to TVs only, and add a test.

### A7. Song details edited while playing *(confirmed)*
Only the single-song editor tells the queue about a new title or artist. Tag cleanup, editing many songs and reading a folder again
do not, so the queue keeps the old text. And the TV is sent the title only when the *song* changes, so even a good edit does not
reach it until the next song. **Fix:** one "songs changed" notice that the queue and the TV both listen to.

### A8. The TV queue says "Air Supply / Artist" *(cause not found)*
The phone's Now Playing and the TV take the title from the same place in the code, so they should not differ. A7 is the nearest
thing found, but it does not explain two different titles at once. **Next step:** log what the phone sends, on the real TV.

### A9. Lyrics font on the web page *(confirmed, small)*
[lyric_font.dart](../lib/features/karaoke/lyric_font.dart). On the web player, tapping *Lyrics font* in the background sheet does
nothing (it looks for a phone folder). It was put on the "safe for the web" test list in 1.0.96 without checking this; the list's
comment is wrong about it. **Fix:** hide the row on the web.

## B. Safety and privacy

The app is for your own Wi-Fi, so none of these is urgent.

| # | What | Suggestion |
|---|---|---|
| B1 | Android's own cloud backup is on by default, and can include the pairing tokens | Turn it off, or leave the tokens out; the app has its own backup |
| B2 | Party score: one phone can join again under new names and vote many times | Remember the phone, count one vote |
| B3 | The TV's code is 4 digits with no waiting time between tries (a new code after 5 wrong ones) | Add a few seconds' wait after a wrong code |
| B4 | Party guests: no limit on how many join or how much they send | Limit both |
| B5 | Update check skips the file check if GitHub gives no checksum | Refuse instead (Android still checks the signature, so the risk is low) |

Good as it is: the host page needs its own secret, guest names are not put into the page as code, songs and videos are served only with a key, and updates come only from this project.

## C. Clean code

| # | What | Why it matters |
|---|---|---|
| C1 | `party_stage.dart` is 1,697 lines and handles songs, TV, score, idle list and background video at once | A2, A3 and A4 all come from this. Moving the song flow into its own class, with clear states (*select, opening, singing, waiting for score, score*), would fix the cause. **Best clean-up of all** |
| C2 | 167 places ignore an error without a trace | Many are right; the rest are why "nothing happens" is hard to explain. Start with the TV and YouTube, writing to the playback log that exists |
| C3 | Biggest screens: `ambience_view.dart` (3,567), `music_browser.dart` (2,120), `settings_screen.dart` (1,857) | Split only when next worked on; no bug found there |
| C4 | The phone's address is built by hand three times in `tv_display_server.dart` | One helper |
| C5 | Two more private clock formatters on the TV screens | The code map says to use `formatDuration` |
| C6 | Comments left above the wrong thing (`TvDisplay`, `ask`, `SingerStats`, `_syncRotation`) | They mislead the next reader |
| C7 | `settings_screen.dart` hides unused-variable warnings for the whole file | Remove it and clean what shows up |

## D. Project upkeep

- **Packages.** `sqlite3_flutter_libs` is marked end-of-life in its next version, so plan that move with `drift`. Riverpod, go_router
  and file_picker are one or more major versions behind. Nothing is broken; do one at a time, each in its own release.
- **Old Android.** A build comment says "Android 6+", but this Flutter's minimum is Android 7. Correct the comment; a box still on 6 cannot install.
- **Untidy folders.** Two build folders under `third_party/flutter_soloud/android` should be git-ignored.
- **Out-of-date docs.** [20_NEXT_TASKS.md](20_NEXT_TASKS.md) says v1.0.15 and [24_CODE_MAP.md](24_CODE_MAP.md) says v1.0.70. The first also lists merges that [25](25_REDUNDANCY_AUDIT.md) says are done.

## E. What would improve the app most

1. **An evening of real testing.** 243 open checks is too many. Pick the 20 that matter for a party night and drop the rest.
2. **A "send log" button** on the TV and phone. Today's two TV problems could not be solved because nothing recorded what happened.
3. **A party rehearsal test:** connect a TV, sing, lose the TV, stop, leave. It would have caught A2, A3 and A4.

## Suggested order

1. **1.0.97, TV and party fixes:** A1 to A6 and A9, with the uncommitted TV work.
2. **Real test** on the Mi Box; settle A1 and A8.
3. **1.0.98:** A7, B1, the send-log button (E2), C2 for the TV. *Done; C2 also covers YouTube and the party.*
4. **Then** C1, before any more party features. *Done in 1.0.98: `party_flow.dart` and `party_tv.dart`, behind the party rehearsal test.*
5. **1.0.99:** E1 (20 checks at the top of [19](19_PHONE_TEST_CHECKLIST.md)), and the parts only skimmed before: Backup, Ambience and group play, plus cropping on the TV. *Done. Backup and the Ambience restore left things out (now put back); the TV's large text setting broke its screens (fixed); group play read through, nothing found.*
