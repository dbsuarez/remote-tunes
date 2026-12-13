# TV Standalone Party Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** From the TV home, start a whole karaoke party on the TV itself, picked with the remote and from guests' phone browsers, with
everything read from the TV's own RemoteTunes folder.

**Architecture:** The phone's party screen (`PartyStageScreen`) gets a `headless` mode: its state (flow, queue, idle pages, BGV rotation,
mirror to the TV, remote asks, recap, guest server hooks) runs, its build draws nothing. On the TV, `TvParty` loads the songs from
`/sdcard/RemoteTunes`, links to the TV's own display server over 127.0.0.1 as a phone would, and mounts the headless party at the root
of `TvApp`. The TV screens and overlays stay as they are; a party menu on the remote's Menu key reaches the party through a small
control object. (This is the design's PartyHost: the stage's state, used without its drawing, so there is one copy of the logic.)

**Tech Stack:** Flutter 3.38 / Dart, flutter_test, existing TV protocol (`tv_protocol.dart`), `PartyServer`, `SongPack`.

**Spec:** docs/superpowers/specs/2026-12-13-tv-standalone-party-design.md

## Global Constraints

- One APK for phone and TV; the TV is armeabi-v7a, Android 12, 1920x1080; videos there only play as a platform view (already handled).
- Files in the usual layout: `/storage/emulated/0/RemoteTunes/{DATA,MyKarMid,MyPacks,BGV,BGP,SF,Score,Applause,Fonts,Vocal Numbers}`.
- The phone party must behave as before: `test/karaoke/party_stage_test.dart` passes without changed expectations.
- Everything works with a TV remote (D-pad, OK, Back, Menu); nothing needs touch.
- Writing style of the code: comments in plain words as in the rest of the repo; no `dart format` on whole files.

## Review Focus

- No song pack on the TV (folder empty or no access): Start a party says why (no songs / allow file access) instead of an empty party.
- A phone connects while the TV party runs: the TV party ends cleanly (no second sound, the queue is kept for next time).
- Back on the remote during a TV party: asks before ending (it is the only way out without the menu).
- The TV party's own self-link must not be offered as "a phone" anywhere (name "This TV", not listed as a known phone).
- The recap after End shows on the TV for a while, then the TV home comes back by itself.

---

### Task 1: One loader for the songs (phone library and TV)

**Files:**
- Modify: `lib/features/karaoke/karaoke_shelf.dart`
- Modify: `lib/features/karaoke/karaoke_library.dart` (`_scan`, lines ~372-415)
- Test: `test/karaoke/karaoke_shelf_test.dart` (new)

**Interfaces:**
- Produces: `Future<ShelfLoad> loadKaraokeShelf({required String dataFolder, required String packsFolder, required String customFolder})`
  that sets `SongPack.current`, `MachineNumbers.current`, `KaraokeShelf.custom`; `ShelfLoad` has `List<String> paths` (sorted by name),
  `Map<int, String> custom`, `String? problem`, `List<String> notes`.

- [ ] **Step 1:** test `'no folders: no songs and no problem'` (temp dirs that do not exist → `paths` empty, `problem` null,
  `KaraokeShelf.songs()` empty) and `'MyKarMid songs are numbered and on the shelf'` (one valid `.kar` from `karaoke_session_test.dart`'s
  `song()` bytes written as `120130 - A - B.kar` → `custom[120130]` set, `KaraokeShelf.songs().single.number == 120130`).
- [ ] **Step 2:** run, expect fail (function missing).
- [ ] **Step 3:** move the body of `_scan`'s try-block into `loadKaraokeShelf`; `_scan` calls it and keeps its own `_needsAccess` message.
- [ ] **Step 4:** `flutter test test/karaoke/karaoke_shelf_test.dart test/karaoke/` pass.

### Task 2: Headless party stage with a control

**Files:**
- Modify: `lib/features/karaoke/party_stage.dart`
- Test: `test/karaoke/party_headless_test.dart` (new)

**Interfaces:**
- Produces: `PartyStageScreen({..., bool headless = false, PartyStageControl? control, VoidCallback? onClose, Duration recapFor = const Duration(seconds: 25)})`.
- Produces: `class PartyStageControl { Future<void> Function()? end; Future<void> Function()? skip; bool Function(PartySong song)? reserve; String? Function()? joinUrl; }`
  (filled by the state in `initState`, cleared in `dispose`).

- [ ] **Step 1:** tests (fake engine/TV as in party_stage_test's `withTv`):
  - `'headless draws nothing of the stage'`: `find.text('Select a Song')` findsNothing, no `party-keypad-tab`.
  - `'a song reserved through the control plays on the linked TV'`: `linkedTv: () => link`, `control.reserve!(songs[0])` → TV sound
    `calls` contains `'play'`, TV `display.party?['kind']` becomes `'wait'`/`'next'` then music.
  - `'end through the control: no dialog, the recap on the TV, then onClose'`: after one scored song, `control.end!()` → no
    `END SESSION?`, TV party kind `'recap'`, after `recapFor` `onClose` called once.
- [ ] **Step 2:** run, expect fail.
- [ ] **Step 3:** `build` returns `const SizedBox.shrink()` when `headless`; `_end` gets `{bool ask = true}` and in headless skips
  the confirm dialog and `showPartyRecap`, waits `recapFor` (cancelled by dispose) then calls `onClose` instead of `Navigator.pop`;
  `_back` in headless does nothing; the control's `skip` is `_flow.stop`, `reserve` is `_reserve`, `joinUrl` returns `_joinAt`.
  Headless also starts the guest server at once (`widget.server.start(wanted: widget.port)`).
- [ ] **Step 4:** `flutter test test/karaoke/party_headless_test.dart test/karaoke/party_stage_test.dart` pass.

### Task 3: The TV links to itself; a background video by its file

**Files:**
- Modify: `lib/features/tv/tv_karaoke_engine.dart` (`tellVideo`), `lib/features/tv/tv_display_server.dart` (`_background`, `_replacePhone`)
- Test: `test/tv/tv_bgv_test.dart`

**Interfaces:**
- Produces: `TvKaraokeEngine.local` (bool, true when the link's host is `127.0.0.1`/`localhost`): `tellVideo` then sends
  `{'file': path, 'name': ..., if (picture) 'kind': 'picture'}` and starts no file server.
- Produces: `TvDisplayServer._background` shows `m['file']` directly when it is a `String` and the file exists.
- Produces: `TvDisplayServer.selfName = 'This TV'` used as the phone name of the self-link (logged as such).

- [ ] **Step 1:** test `'a TV linked to itself is given the background as a file'`: connect `TvKaraokeEngine` to 127.0.0.1, `tellVideo(tmpFile)`
  → `tv.display.bgv == tmpFile.path` and no `/cast/bgv` url.
- [ ] **Step 2:** run, fail. **Step 3:** implement. **Step 4:** `flutter test test/tv` pass.

### Task 4: TvParty – start, run, end

**Files:**
- Create: `lib/features/tv/tv_party.dart`
- Modify: `lib/features/tv/tv_app.dart` (root `Stack` with the headless party), `lib/features/tv/tv_display_screen.dart` (gives `TvParty` its server)
- Test: `test/tv/tv_party_alone_test.dart` (new)

**Interfaces:**
- Consumes: Task 1 `loadKaraokeShelf`, Task 2 headless stage + `PartyStageControl`, Task 3 self-link.
- Produces: `class TvParty { static final ValueNotifier<TvParty?> current; static Future<String?> start(TvDisplayServer server, {String root = '/storage/emulated/0/RemoteTunes'}); final PartyStageControl control; Widget get stage; Future<void> end(); }`
  `start` returns null when running, or why not (`'No songs on this TV. Put the song pack in RemoteTunes/DATA.'`, or the file-access text).

- [ ] **Step 1:** tests with temp root and fake engines:
  - `'with no songs it says why and does not start'`.
  - `'it starts: the TV shows the party select page and the guest server runs'` (`server.display.partyOn`, party kind `'idle'`,
    `TvParty.current.value != null`).
  - `'a phone that connects ends the TV party'` (connect a second `TvKaraokeEngine` with the pin → `TvParty.current.value == null`,
    the queue kept via `LastQueue.keep`).
- [ ] **Step 2:** run, fail.
- [ ] **Step 3:** implement: load shelf; `PartyRules.load()`; `KaraokeReservations`; `PartyServer` configured as in
  `karaoke_library.dart` lines 157-169 (search/byNumber/songbook/allSongs from `KaraokeShelf`); self-link
  `TvKaraokeEngine.connect('127.0.0.1', server.port, phoneName: TvDisplayServer.selfName, pin: server.pin)`; the stage
  `PartyStageScreen(headless: true, engine: server.engine, store: server.store, linkedTv: () => link, control: control, onClose: end, songs: KaraokeShelf.songs(), ...)`;
  end on `link.lost`. `TvApp` wraps `home` in a `Stack` with `ValueListenableBuilder(TvParty.current)` drawing `Offstage(child: party.stage)`.
- [ ] **Step 4:** `flutter test test/tv` pass.

### Task 5: Start a party and the party menu on the remote

**Files:**
- Create: `lib/features/tv/tv_party_menu.dart`
- Modify: `lib/features/tv/tv_home.dart` (a "Start a party" card, key `tv-start-party`), `lib/features/tv/tv_display_screen.dart` (`_onKey`: Menu / Back during a TV party)
- Test: `test/tv/tv_party_menu_test.dart` (new)

**Interfaces:**
- Consumes: Task 4 `TvParty`.
- Produces: `Future<void> showTvPartyMenu(BuildContext context, TvParty party)` with focusable buttons keys `tpm-invite`,
  `tpm-find`, `tpm-skip`, `tpm-settings`, `tpm-end`; `tpm-find` opens a search box (TV keyboard) listing matches from
  `KaraokeShelf.songs()` by number or words, OK reserves (`control.reserve`); `tpm-invite` shows the join QR large (`control.joinUrl`);
  `tpm-settings` opens `showPartySettings`; `tpm-end` asks, then `party.end()`.
- Back during a TV party opens the same menu (not leaving); Menu (`LogicalKeyboardKey.contextMenu`) too.

- [ ] **Step 1:** tests: the card starts a party (`TvParty.current` set); Menu opens `tpm-end`; End → confirm → recap kind on the
  display; Find a song: typing `Hero` lists it, OK → reserved (`reservations.length == 1`).
- [ ] **Step 2:** run, fail. **Step 3:** implement. **Step 4:** `flutter test` (all) pass.

### Task 6: On the Smart TV Pro

- [ ] Grant file access: `adb -s 192.168.1.4:5555 shell appops set com.remotetunes.remote_tunes MANAGE_EXTERNAL_STORAGE allow`.
- [ ] Build arm preview (`--target-platform android-arm --build-number=<code-1000>`), install with `adb -s 192.168.1.4:5555 install -r`.
- [ ] Start a party from the TV home; reserve from a phone browser via the QR; sing; End; recap; home comes back. Watch `adb logcat`.
- [ ] Changelog entry (next version), then ask the owner before commit / tag / push.
