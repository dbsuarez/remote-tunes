# Get songs and extras from the internet (MEGA) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** *Get songs and extras* gets "From the internet": paste a MEGA folder link once, see the kinds with sizes, get them, and
later *Check for updates* fetches only what the owner added or replaced.

**Architecture:** A MEGA folder reader (list + key decryption) turns the folder into the same `ShareFile` list the nearby way
uses, with a "mine" view built from a small record (path → MEGA time), so `toFetch`/`missingByKind` and the Get screen work
unchanged. A MEGA copier downloads, decrypts (AES-CTR, from a range) and puts files in place, running in its own isolate and
sending progress back. The Get screen gets a second source.

**Tech Stack:** Flutter/Dart, `dart:io` HttpClient, `pointycastle` (already in pubspec.lock 4.0.0, made a direct dependency),
`crypto` md5, `shared_preferences`.

**Spec:** docs/superpowers/specs/2026-12-18-get-online-design.md

## Global Constraints

- The link is a secret: never in code, the repo, test files (tests make their own fake folder and key), logs (write *a MEGA link*), or a Send-log file.
- Nothing here is deleted except: a `.part` that is too long, and a downloaded file whose md5 is in `builtInSources` (sound_tidy.dart).
- A file is replaced only by MEGA's file of the same place, when it changed (size differs, or the record has another MEGA time).
- The top folder's name is left out of each path; a path's first folder `Score` or `Applause` becomes `Sounds`; paths outside the nine `shareKinds` are left out; unsafe paths (`..`, `\`) are left out.
- Not on Wi-Fi: *This uses mobile data: 1.2 GB.* before copying (size by `sizeText`).
- Quota: *MEGA's free download limit is reached for now. What came is kept; try again in a few hours.*
- Decryption never runs on the screen's thread.
- Tests: plain `test()` with a real local `HttpServer` for anything on the network (a widget test's HttpClient answers 400); widget tests inject fakes.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; stage with `git add -u` plus named new files.

## Review Focus

- A link pasted with extra text around it (a chat message), or MEGA's older form `#F!id!key` → the link is still found.
- The copy stopped halfway through a big file at an odd byte (not a multiple of 16) → the next try goes on from there and the file decrypts right.
- A file the person already has (same size, came nearby) → not fetched, and recorded so a later replaced file in MEGA is seen.
- The folder link is changed or removed by the owner → a clear message, the kept link can be forgotten, nothing on the phone touched.
- MEGA's quota mid-copy → the copy stops at once (no 3 retries per remaining file) with the quota message; what came is kept and recorded.

---

### Task 1: MEGA folder reader

**Files:**
- Create: `lib/features/share/mega_folder.dart`
- Modify: `pubspec.yaml` (add `pointycastle: ^4.0.0` under dependencies)
- Test: `test/share/mega_folder_test.dart`, helper `test/share/mega_fake.dart` (builds an encrypted fake folder and serves it)

**Interfaces:**
- Produces:
  - `class MegaLink { final String id; final Uint8List key; static MegaLink? find(String text); String get text; }` — `find` takes the first `mega.nz/folder/<id>#<key>` (or `mega.nz/#F!<id>!<key>`) in any text; key is base64url of 16 bytes, else null. `text` is the canonical `https://mega.nz/folder/<id>#<key>`.
  - `typedef MegaFile = ({String rel, int size, int ts, String handle, Uint8List key, Uint8List iv});` — `key` 16-byte AES key, `iv` 8 bytes (a[4],a[5]); `ts` MEGA seconds.
  - `typedef MegaFolder = ({String name, List<MegaFile> files});`
  - `sealed class MegaResult<T>`: `MegaOk<T>(T value)`, `MegaGone` (API -9/-2/-11: link wrong or removed), `MegaLimit` (API -17 or HTTP 509), `MegaOffline` (no answer).
  - `Future<MegaResult<MegaFolder>> fetchMegaFolder(MegaLink link, {String api = megaApi})`; `const megaApi = 'https://g.api.mega.co.nz';`
  - `MegaFolder? readMegaNodes(List nodes, Uint8List folderKey)` (pure; null if the list makes no sense).
  - `Uint8List megaEcbDecrypt(Uint8List key, Uint8List data)`, `Uint8List megaCbcDecrypt(Uint8List key, Uint8List data)` (zero IV, no padding) — used by Task 1 and the fake.
- Algorithm (not determined by the tests): POST `$api/cs?id=<n>&n=<id>` body `[{"a":"f","c":1,"ca":1,"r":1}]` → `[{"f":[nodes]}]`; an int (or `[int]`) is an error code. Node key: split `k` on `/`, each `handle:key`; use the pair whose handle is `nodes[0]['h']`, else the first; ECB-decrypt with the folder key. File (t=0): 32 bytes as 8 big-endian uint32 `a`, AES key = `a[i]^a[i+4]` (i<4), iv = `a[4],a[5]`; folder (t=1): the 16 bytes. Attributes: CBC-decrypt `a`, strip trailing zeros, must start with `MEGA`, JSON `n`. Paths by parent `p`; drop the first part (root name).

- [ ] **Step 1: Write the fake and the failing tests** — `mega_fake.dart`: `MegaFake.build(Map<String, List<int>> files, {String root = 'RemoteTunes', bool addedLater = false})` encrypts nodes the way MEGA does (`addedLater`: each node's `k` has a foreign `xxxxxxxx:key` pair first, then the root's), `serve()` starts an `HttpServer` answering `/cs` (`f` and `g`, `g` returning `http://127.0.0.1:<port>/dl/<handle>`) and `/dl/<handle>` (AES-CTR encrypted bytes, honouring `Range: bytes=N-` with 206), plus switches `gone`, `limitAfter(n bytes)`. Tests:

```dart
test('finds the link in a chat message and in the old form', () {
  expect(MegaLink.find('here: https://mega.nz/folder/AbC123xy#$k16 enjoy')!.id, 'AbC123xy');
  expect(MegaLink.find('https://mega.nz/#F!AbC123xy!$k16')!.id, 'AbC123xy');
  expect(MegaLink.find('https://mega.nz/file/AbC123xy#$k16'), isNull);
  expect(MegaLink.find('https://mega.nz/folder/AbC123xy#short'), isNull);
});
test('lists the folder: root name dropped, Score/Applause to Sounds, other folders kept for the filter', ...);
  // files 'DATA/a.rtpack', 'Score/drum.mp3', 'Applause/clap.wav', 'notes.txt'
  // rels == {'DATA/a.rtpack', 'Sounds/drum.mp3', 'Sounds/clap.wav', 'notes.txt'}; sizes match; folder name 'RemoteTunes'
test('reads files added after sharing (several keys)', ...); // addedLater: true → same rels
test('a removed folder is MegaGone; nobody there is MegaOffline', ...);
```

- [ ] **Step 2: Run** `flutter test test/share/mega_folder_test.dart` — Expected: FAIL (mega_folder.dart missing).
- [ ] **Step 3: Implement** `mega_folder.dart` as in Interfaces (pointycastle `AESEngine` for ECB block-by-block; CBC by XOR chaining with a zero IV). `flutter pub get`.
- [ ] **Step 4: Run** the test — Expected: PASS; `flutter analyze lib/features/share test/share` clean.
- [ ] **Step 5: Commit** "Get online: read a MEGA folder link (list, keys, names)".

### Task 2: What to fetch from MEGA (the record)

**Files:**
- Create: `lib/features/share/mega_record.dart`
- Test: `test/share/mega_record_test.dart`

**Interfaces:**
- Consumes: `MegaFile`, `ShareFile`, `shareFilesUnder`, `toFetch`, `missingByKind`.
- Produces:
  - `const megaLinkPref = 'mega_link'; const megaTakenPref = 'mega_taken';` (JSON `{rel: ts}`)
  - `Future<String?> keptMegaLink()`, `Future<void> keepMegaLink(MegaLink l)`, `Future<void> forgetMegaLink()` (removes the link only; the record stays).
  - `Future<Map<String, int>> megaTaken()`, `Future<void> megaRecord(Map<String, int> add)`.
  - `List<ShareFile> megaTheirs(List<MegaFile> files)` — `modified: ts * 1000`.
  - `Map<String, ShareFile> megaMine(List<MegaFile> theirs, Map<String, ShareFile> mine, Map<String, int> taken)` — a local file's `modified` becomes `taken[rel]*1000` when recorded, else (same size) MEGA's `ts*1000`; so `toFetch`/`missingByKind` say "same" exactly when size equal and (unrecorded or recorded ts equal).
  - `Map<String, int> megaAdopt(List<MegaFile> theirs, Map<String, ShareFile> mine, Map<String, int> taken)` — unrecorded same-size files to record now.

- [ ] **Step 1: Failing tests:**

```dart
test('missing, other size, or replaced in MEGA is fetched; same size unrecorded is the same', () {
  final theirs = [f('DATA/a', 10, 100), f('DATA/b', 10, 100), f('DATA/c', 10, 200), f('DATA/d', 10, 300)];
  final mine = {'DATA/b': s('DATA/b', 9), 'DATA/c': s('DATA/c', 10), 'DATA/d': s('DATA/d', 10)};
  final taken = {'DATA/d': 250};
  final todo = toFetch(megaTheirs(theirs), megaMine(theirs, mine, taken), {'DATA'});
  expect(todo.map((e) => e.rel), ['DATA/a', 'DATA/b', 'DATA/d']);
  expect(megaAdopt(theirs, mine, taken), {'DATA/c': 200});
});
test('the link and the record are kept; forgetting the link keeps the record', ...); // SharedPreferences.setMockInitialValues
```

- [ ] **Step 2: Run** `flutter test test/share/mega_record_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** `mega_record.dart`.
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** "Get online: the record of what came from MEGA".

### Task 3: The MEGA copier (download, decrypt, resume, quota, built-in sounds; in its own isolate)

**Files:**
- Create: `lib/features/share/mega_get.dart`
- Test: `test/share/mega_get_test.dart`

**Interfaces:**
- Consumes: `MegaLink`, `MegaFile`, `megaApi`, `builtInSources` (sound_tidy.dart), `CopyProgress` (tv_copy.dart).
- Produces:
  - `typedef GetResult = ({int ok, int failed, bool limit});`
  - `class MegaCopier { MegaCopier({required String root, required MegaLink link, required List<MegaFile> files, required void Function(CopyProgress) onProgress, required void Function(String rel, int ts) onTaken, String api = megaApi, Duration every}); Future<GetResult> run(); void stop(); }` — per file like `TvCopier._one`: `.part` resume with `Range: bytes=<have>-`; `g` request `[{"a":"g","g":1,"ssl":2,"n":handle}]`; decrypt with AES-CTR whose 16-byte counter is `iv ‖ uint64be(offset ~/ 16)`, skipping `offset % 16` bytes of the first block; rename into place; `onTaken(rel, ts)`; a file under `Sounds/` whose md5 is in `builtInSources` is deleted after it comes, and still `onTaken`. Up to 3 tries per file; API -17 or HTTP 509 → stop everything at once with `limit: true`.
  - `typedef GetJob = ({Future<GetResult> run, void Function() stop});`
  - `GetJob copyMega({required String root, required MegaLink link, required List<MegaFile> files, required void Function(CopyProgress) onProgress, required void Function(String rel, int ts) onTaken, String api = megaApi})` — runs a `MegaCopier` in `Isolate.spawn`; messages back: progress, taken, done; `stop` sends to the isolate.
  - Log only `'a MEGA link'` and file paths, never `link.text`.

- [ ] **Step 1: Failing tests** (all with `MegaFake.serve()`):

```dart
test('a file comes decrypted to its bytes and is recorded', ...);            // bytes equal, onTaken('DATA/a.kar', ts)
test('goes on from a .part cut at an odd byte', ...);                       // write first 1000 decrypted bytes (1000 % 16 != 0) as .part; result equals the original; the fake saw Range: bytes=1000-
test('a built-in sound that comes is deleted and still recorded', ...);    // builtInSources.add(md5 of the fake's Sounds/clap.mp3); file absent after, onTaken called
test('the quota stops the whole copy at once', ...);                         // limitAfter(0): result.limit true, ok 0, the fake saw one download try, not 3 per file
test('copyMega runs it in its own isolate and stop stops it', ...);         // progress arrives; stop() → run ends with ok < files
```

- [ ] **Step 2: Run** `flutter test test/share/mega_get_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** `mega_get.dart`.
- [ ] **Step 4: Run** — Expected: PASS. Then the speed check: a throwaway `E:/rt_temp/mega_speed.dart` decrypting 64 MB with the Step 3 CTR code under `dart run` — note MB/s in the ledger (PC). If under 40 MB/s on the PC, rule on a faster CTR (whole-block XOR with `Uint32List` views) before going on.
- [ ] **Step 5: Commit** "Get online: the MEGA copier (decrypts off the screen's thread, goes on from where it stopped, stops at MEGA's limit)".

### Task 4: The Get screen's second way

**Files:**
- Modify: `lib/features/share/get_nearby_screen.dart`, `lib/features/share/nearby_get.dart` (`NearbyCopy` results become `GetResult` with `limit: false`), `lib/core/network_addresses.dart` (add `Future<bool> onWifi()` — true when an interface named `wlan0` has a non-link-local IPv4 address; pure part `bool onWifiFrom(List<(String, String)> found)`)
- Test: `test/share/get_nearby_screen_test.dart` (add), `test/core/network_addresses_test.dart` (add)

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces on `showGetNearby`/`GetNearbyScreen` new injectable params: `Future<String?> Function()? clipboard`, `Future<String?> Function(BuildContext)? typeLink` (dialog), `Future<MegaResult<MegaFolder>> Function(MegaLink)? fetchMega`, `GetJob Function(MegaLink, List<MegaFile> todo, void Function(CopyProgress), void Function(String, int))? copyMega`, `Future<bool> Function()? wifi`. Keys: `get-paste` ("Paste the link"), `get-check` ("Check for updates", shown when a link is kept, instead of `get-paste`), `get-forget` ("Forget the link"), `get-link-field`, `get-mobile-data` (dialog), `get-mobile-go`.
- Screen: when nothing is listed, two parts: *From a phone nearby* (text + Scan the QR) and *From the internet* (text: "Get them from the link the owner sent you (a MEGA folder link)." + Paste the link / Check for updates + Forget the link). Paste: the clipboard's text through `MegaLink.find`; none → the type-in dialog. Listing heading: *From the internet*. Before an online copy: not on Wi-Fi → dialog *This uses mobile data: 1.2 GB.* [Cancel] [Get them]. After an online copy: taken files recorded (`megaRecord`), adopted same-size files recorded at listing time; messages: stopped → "Stopped; tap Check for updates to go on.", failed → "N copied, M did not come; tap Check for updates to finish.", limit → the spec's quota words, gone → "That folder is not there any more. Ask for a new link." (the kept link stays until Forget), offline → "MEGA can't be reached. Is this phone on the internet?". The link is kept after a listing works.

- [ ] **Step 1: Failing tests:**

```dart
testWidgets('Paste the link lists the MEGA folder, keeps the link, and offers Check for updates next time', ...);
testWidgets('a clipboard without a link opens the type-in field', ...);
testWidgets('not on Wi-Fi asks first with the size; Cancel copies nothing', ...);       // 'This uses mobile data: 1.2 GB.'
testWidgets('MEGA\'s limit shows its message; what came is recorded', ...);
testWidgets('a removed folder says so; Forget the link brings back Paste the link', ...);
test('onWifiFrom: wlan0 is Wi-Fi; only a hotspot or mobile data is not', ...);
```

- [ ] **Step 2: Run** `flutter test test/share test/core/network_addresses_test.dart` — Expected: the new tests FAIL, the old pass.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** — Expected: PASS; `flutter analyze` clean.
- [ ] **Step 5: Commit** "Get online: From the internet on the Get songs and extras screen".

### Task 5: Release notes, full suite, preview

**Files:**
- Modify: `assets/changelog.md` (`## 1.0.161 — Get songs and extras from the internet`), `assets/to_try.md` (item `phone-get-online · 1.0.161`: Do: on the X695, Get songs and extras > Paste the link (the MEGA link), tick Songs, Get them; then Check for updates. See: the kinds with sizes, the progress card, "All copied"; the second time "Everything is up to date." — and how long the 637 MB pack took).
- Test: the full suite.

- [ ] **Step 1:** Write both entries (the changelog says how the link reaches people and that it fetches only what changed; never the link).
- [ ] **Step 2: Full suite** — `flutter test test/karaoke > E:/rt_temp/k.txt` then the rest with `-j 4` → Expected: all pass (`grep -a -E "\[E\]$"` empty); `flutter analyze` clean.
- [ ] **Step 3: Commit** "Get online: changelog and To try for 1.0.161".
- [ ] **Step 4: Preview on the X695** (`tool/preview.ps1`, `GRADLE_OPTS` -Xmx3g if the daemon dies) and stop my Gradle/Kotlin daemons by PID.
