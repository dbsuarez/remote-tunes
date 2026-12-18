# Share Songs and Extras Nearby — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A phone shares its RemoteTunes songs and extras with a phone nearby by a QR code; the other phone copies what it lacks, and later only what is new or changed.

**Architecture:** The sharing phone reuses the TV copy's key-guarded file server (`TvCopyServer`) and adds a `/list` answer (path, size, last-changed time). The receiving phone scans the QR, fetches the list, works out per kind what is missing or changed (size and time), and copies with the TV copy's copier (`TvCopier`), which then sets each file's time to the sharer's. The TV copy gets the same size-and-time rule.

**Tech Stack:** Flutter 3.38, shelf (server), dart:io HttpClient, mobile_scanner (QR scan), qr_flutter (QR show), shared_preferences.

**Spec:** docs/superpowers/specs/2026-12-18-share-nearby-design.md

## Global Constraints

- Shared folders, in this order, with these names: DATA *Songs*, MyPacks *Extra song packs*, MyKarMid *Your own songs*, SF *Sound fonts*, BGV *Background videos*, BGP *Background pictures*, Fonts *Fonts for the words*, Sounds *Party sounds*, Vocal Numbers *Spoken numbers*.
- Never shared: Logs, Party photos, updates, Songbooks, settings; nothing outside those nine folders; no `.part` file.
- Same file = same size and same last-changed time (ms; a difference under 2000 ms counts as the same: some file systems keep whole seconds or two).
- Nothing on the receiving phone is deleted; a file is replaced only by the sharer's file of the same path when size or time differ.
- A song pack's list (`.rtidx`) is copied after every other file of the copy.
- The server answers only with its key, only while the share screen is open.
- Copy strings are the spec's: *Share songs and extras*, *Get songs and extras*, *Scan the QR*, *Get them*, *Up to date*.
- Video kind (BGV) is not ticked at first.
- Every file pick uses the app's own browser (none needed here); all UI words plain, as in the app.
- Tests: `unset MSYS_NO_PATHCONV; export TEMP='E:\rt_temp' TMP='E:\rt_temp'`; full suite as two runs (`test/karaoke`, then the rest with `-j 4`).

## Review Focus

- The share screen closed while the other phone copies: the copy stops with a plain message, keeps what came (`.part`), and the next scan goes on from there.
- A sharer whose file is older than the receiver's (the receiver changed it): it is replaced only when different; this is by design (the sharer is the source) — the test pins that a different time replaces it.
- No room: free space less than what is ticked — *Get them* says how much is missing and copies nothing.
- A QR that is not a share (a Player pairing QR, a URL): the scan screen says so and keeps scanning.
- The receiving phone without file access: it asks for access (the same button as the empty Karaoke screen) instead of failing file by file.

---

### Task 1: The list of shared files and what to copy

**Files:**
- Create: `lib/features/share/share_files.dart`
- Test: `test/share/share_files_test.dart`

**Interfaces:**
- Produces:
  - `typedef ShareFile = ({String rel, int size, int modified});` (`rel` from RemoteTunes with `/`, `modified` ms since epoch)
  - `const shareKinds = <String, String>{'DATA': 'Songs', 'MyPacks': 'Extra song packs', 'MyKarMid': 'Your own songs', 'SF': 'Sound fonts', 'BGV': 'Background videos', 'BGP': 'Background pictures', 'Fonts': 'Fonts for the words', 'Sounds': 'Party sounds', 'Vocal Numbers': 'Spoken numbers'};`
  - `Map<String, ShareFile> shareFilesUnder(String root)` — every file under the nine folders, keyed by `rel`, no `.part`.
  - `bool sameFile(ShareFile a, ShareFile b)` — same size and `|modified| < 2000`.
  - `List<ShareFile> toFetch(Iterable<ShareFile> theirs, Map<String, ShareFile> mine, Set<String> kinds)` — theirs in a ticked kind, missing here or not `sameFile`; `.rtidx` files last; no `rel` with `..` or a leading `/`.
  - `Map<String, ({int files, int bytes})> missingByKind(Iterable<ShareFile> theirs, Map<String, ShareFile> mine)` — for every kind of `shareKinds` that theirs has, what is missing (0 files: up to date).

- [ ] **Step 1: Write the failing tests** (temp folder root)
  - `shareFilesUnder` finds `DATA/songs.rtpack`, `BGV/View/a.mp4`, `Sounds/90 to 99.mp3`; leaves out `Logs/x.txt`, `Party photos/p.jpg`, `DATA/songs.rtpack.part`, `Songbooks/b.pdf`.
  - `sameFile((rel:'a',size:5,modified:1000),(rel:'a',size:5,modified:2500))` is true; size 6 false; modified 4000 false.
  - `toFetch`: missing file in; same file out; different size in; different time in; a kind not ticked out; `DATA/songs.rtidx` after `DATA/songs.rtpack` and after `BGV/a.mp4`; `../x` and `/etc/x` out.
  - `missingByKind`: `{'DATA': (files: 1, bytes: 611)}` style counts; a kind with all same → `(files: 0, bytes: 0)`.
- [ ] **Step 2: Run** `flutter test test/share/share_files_test.dart` — Expected: FAIL (no file).
- [ ] **Step 3: Implement** in `share_files.dart` (`File.lastModifiedSync().millisecondsSinceEpoch`; listing as `filesUnder` in tv_copy.dart does).
- [ ] **Step 4: Run** the test — Expected: PASS.
- [ ] **Step 5: Commit** `git add lib/features/share/share_files.dart test/share/share_files_test.dart`.

### Task 2: The server's list and the copier keeping the time

**Files:**
- Modify: `lib/features/tv/tv_copy.dart` (`TvCopyServer`, `TvCopier`)
- Test: `test/tv/tv_copy_test.dart` (exists: add tests)

**Interfaces:**
- Consumes: `ShareFile`, `shareFilesUnder` (Task 1).
- Produces:
  - `TvCopyServer(List<String> files, {Map<String, Object?> Function()? list})` — `GET /list?k=<key>` answers `list()` as JSON (404 when `list` is null; 403 without the key).
  - `TvCopier(..., Map<String, int> modifiedOf = const {})` — after a file is in place (also when it was already complete), `setLastModifiedSync` to `modifiedOf[rel]` when given; a refusal goes to `onProblem(rel, 'its time could not be set')` and the file still counts as copied.

- [ ] **Step 1: Write the failing tests**
  - Server with `list: () => {'name': 'Ana', 'files': [[0, 'DATA/a', 3, 1000]]}`: `/list?k=key` → 200 with that JSON; `/list?k=bad` → 403; a server without `list` → 404 on `/list`.
  - Copier with `modifiedOf: {'DATA/a': 1700000000000}` copies `DATA/a` and its `lastModifiedSync()` is that time.
- [ ] **Step 2: Run** `flutter test test/tv/tv_copy_test.dart` — Expected: the new tests FAIL.
- [ ] **Step 3: Implement** both (the existing `/copy/<i>` answer unchanged).
- [ ] **Step 4: Run** `flutter test test/tv` — Expected: PASS (old TV copy tests too).
- [ ] **Step 5: Commit**.

### Task 3: The share QR and a scan screen for it

**Files:**
- Create: `lib/features/share/share_qr.dart`
- Modify: `lib/features/controller/qr_scan_screen.dart` (generic reader)
- Test: `test/share/share_qr_test.dart`, `test/controller/qr_scan_screen_test.dart` if it exists (keep passing)

**Interfaces:**
- Produces:
  - `class ShareQr { const ShareQr({required this.base, required this.key, required this.name}); final String base; final String key; final String name; String encode(); static ShareQr? parse(String raw); }` — text form `rtshare:<base>?k=<key>&n=<name, url-encoded>`; `base` is `http://<ipv4>:<port>`; `parse` returns null for anything else (a Player pairing QR, `https://…`, a bad port).
  - `QrScanScreen({Object? Function(String raw)? read, String wrong})` — default `read` is `PairingQr.parse` with today's message; pops with what `read` returns.

- [ ] **Step 1: Write the failing tests** — round trip with name `Dan's phone`; `parse('https://x')`, a Player pairing QR text, `rtshare:http://1.2.3.4:99999?k=a&n=b` → null.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement**; the Controller's call of `QrScanScreen()` unchanged in behaviour.
- [ ] **Step 4: Run** `flutter test test/share test/controller` — Expected: PASS.
- [ ] **Step 5: Commit**.

### Task 4: Share songs and extras (the sharing phone)

**Files:**
- Create: `lib/features/share/share_nearby_screen.dart`
- Test: `test/share/share_nearby_screen_test.dart`

**Interfaces:**
- Consumes: `shareFilesUnder` (1), `TvCopyServer(list:)` (2), `ShareQr` (3), `localIpv4Addresses()` (lib/core/network_addresses.dart), `ScreenAwake.during`, `KeepAlive().hold/release`.
- Produces: `class ShareNearbyScreen extends StatefulWidget { const ShareNearbyScreen({super.key, this.root = remoteTunesRoot, this.name, this.addresses = localIpv4Addresses}); }`

Shows: title *Share songs and extras*; the QR (`qr_flutter`, key `share-qr`) of `ShareQr(base: http://<first address>:<port>, key, name)`; the address in words under it (key `share-address`); what is shared, by kind, with sizes (key `share-kind-<folder>`); *Keep this screen open while the other phone copies.* The server starts on open with every file of `shareFilesUnder(root)` (absolute paths; the list answer is `{'name': name, 'files': [[i, rel, size, modified]…]}`) and stops on close; the screen stays on and Android keeps the app alive while it is open. No address (no Wi-Fi or hotspot): *Connect to Wi-Fi (or turn on the hotspot) to share.* and no QR.

- [ ] **Step 1: Write the failing tests** (temp root with `DATA/songs.rtpack` 3 bytes, `Logs/l.txt`; `addresses: () async => ['127.0.0.1']`)
  - The QR and `share-address` show; `share-kind-DATA` shows *Songs*; no `Logs`.
  - With `tester.runAsync`, the address's `/list?k=<key from the QR>` answers one file `DATA/songs.rtpack` of size 3.
  - After the screen is popped, the same request fails (server stopped).
  - `addresses: () async => []` shows the Wi-Fi message and no QR.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/share` — Expected: PASS.
- [ ] **Step 5: Commit**.

### Task 5: Get songs and extras (the receiving phone)

**Files:**
- Create: `lib/features/share/get_nearby_screen.dart`
- Test: `test/share/get_nearby_screen_test.dart`

**Interfaces:**
- Consumes: Tasks 1–3, `TvCopier`, `ProgressDialog` + `ImportProgress` (lib/features/library/import_actions.dart, import_service.dart), `FileAccess().space()` / `canWriteAll()`, `sizeText` (tv_copy.dart).
- Produces: `Future<bool> showGetNearby(BuildContext context, {String root = remoteTunesRoot, Future<ShareQr?> Function(BuildContext)? scan, HttpClient Function()? client, Future<({int free, int total})?> Function()? room})` — true when files came (Karaoke reads its songs again).

Flow: *Get songs and extras* → *Scan the QR* (key `get-scan`; default `scan` pushes `QrScanScreen(read: ShareQr.parse, wrong: "That QR code isn't a share. On the other phone: Karaoke > ⋮ > Share songs and extras.")`) → fetches `/list` → one tick row per kind (key `get-kind-<folder>`: name, *611 MB* to get, or *Up to date* and not tickable); BGV unticked, the others ticked → *Get them* (key `get-them`; shows the total) → room check (`free < bytes + 50 MB` → *Not enough room: 1.2 GB more is needed.*, nothing copied) → copy with `ProgressDialog(key: 'get-copying', title: 'Getting songs and extras', onStop: …)`, the screen on and the app kept alive, `TvCopier(modifiedOf:)` → result: *All copied: 12 files.* / *11 copied, 1 did not come; scan again to finish.* / stopped: *Stopped; scan again to go on.* Nothing missing at all: *Everything is up to date.* The sharer gone (list fetch fails): *The other phone is not there any more. Is its share screen still open, on the same Wi-Fi?* Without file access: the *Allow access to files* button (as Karaoke's empty screen), no copy.

- [ ] **Step 1: Write the failing tests** (a real `TvCopyServer(list:)` on 127.0.0.1 serving a temp "phone" root; receiver temp root; `scan` returns its `ShareQr`; use `tester.runAsync` for the HTTP)
  - Kinds show with sizes; BGV row unticked, DATA ticked; *Get them* copies DATA and not BGV; the copied file has the sharer's time; `showGetNearby` returns true.
  - A second run: DATA shows *Up to date*; with nothing else ticked, *Everything is up to date.*
  - The sharer changes `DATA/songs.rtidx` (new bytes, new time): the next run fetches only it.
  - `room: () async => (free: 10, total: 100)` → the not-enough-room message, no file written.
  - The server stopped before the list: the not-there message.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/share` — Expected: PASS.
- [ ] **Step 5: Commit**.

### Task 6: In the app, and the TV copy's same rule

**Files:**
- Modify: `lib/features/karaoke/karaoke_library.dart` (menu, empty screen)
- Modify: `lib/features/tv/tv_copy.dart` (`toCopy`), `lib/features/tv/tv_display_server.dart` (`_space`, `_copy`), the phone's side that builds the copy message (`tv_copy_screen.dart`)
- Modify: `assets/changelog.md` (1.0.159), `assets/to_try.md`
- Test: `test/karaoke/karaoke_playlist_ui_test.dart` or the Karaoke library test that has the menu; `test/tv/tv_copy_test.dart`

**Interfaces:**
- Consumes: `ShareNearbyScreen` (4), `showGetNearby` (5), `sameFile` (1).
- Produces: Karaoke ⋮ items `karaoke-share` *Share songs and extras* and `karaoke-get` *Get songs and extras* (after *Add karaoke files*); the empty screen's button `karaoke-get-nearby` *Get songs and extras from a phone nearby* above *Add karaoke files*, and its text starts *No songs yet. Get them from a phone nearby, or add a karaoke zip.*; after `showGetNearby` returns true, `_scan()`.
- TV copy: the TV's space answer lists `[rel, size, modified]`; the copy message lists `[i, rel, size, modified]`; `toCopy` compares with `sameFile` when both have a time, else size only (an older TV or phone); the TV's `TvCopier` gets `modifiedOf`.

- [ ] **Step 1: Write the failing tests** — the two menu items open their screens; the empty screen's button calls `showGetNearby` (inject) and a true answer scans again; `toCopy` with a same-size different-time file includes it; with no time on one side, size only (old behaviour).
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement**; changelog line under 1.0.159: **Share songs and extras with a phone nearby** (Karaoke ⋮ > *Share songs and extras* shows a QR; on the other phone *Get songs and extras* > *Scan the QR*, tick what to get, *Get them*; later only what is new or changed; the TV copy now also sees a changed file of the same size). To try: `phone-share-nearby` (two phones: X695 shares, the tablet gets; then add a song on the X695 and get again: only it comes).
- [ ] **Step 4: Run** the full suite (two runs) and `flutter analyze` — Expected: all pass, no issues.
- [ ] **Step 5: Commit**.
