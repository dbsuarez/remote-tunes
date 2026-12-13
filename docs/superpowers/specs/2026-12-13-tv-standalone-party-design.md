# The TV as a karaoke machine on its own

## Why

The owner's family lives far from the owner. The owner wants them to sing on their TV (the Smart TV Pro) whenever they like, without the
owner's phone and without RemoteTunes on any other device. Only the TV has the app. Karaoke is what has to work; music, YouTube and the
rest of the TV app may stay as they are.

## Goals

- From the TV home, **Start a party** runs the whole party on the TV: songs, queue, singers, scoring, background videos, sounds,
  recap.
- Songs are picked and queued **with the TV remote** (number keys of a keyboard remote, the TV's Karaoke search) **and from guests'
  phones**, through the QR page in a phone browser (no app).
- Everything the party needs is read from the TV's own `RemoteTunes` folder, laid out as on a phone.

## Non-goals

- No new song formats, no cloud, no new guest features beyond what the phone party's guest page already has.
- The phone party is not changed in what it does (only where its logic lives).

## Anti-goals

- Two copies of the party logic that drift apart.
- A party that needs touch or a mouse on the TV.
- Breaking the phone party while moving its logic.

## Constraints

- Same APK for phone and TV (armeabi-v7a on this TV, Android 12, 1920x1080, Amlogic; videos only play as a platform view).
- The TV reads `/sdcard/RemoteTunes` (needs all-files access on the TV, granted once).
- Updates come through the TV's own GitHub updater.

## Approaches

- **A. The TV connects to itself (chosen by the owner).** The party's logic runs without a screen inside the TV app and links to the TV's
  own display server over the TV itself (127.0.0.1), exactly as a phone does. The TV screens, remote keys and party overlays stay as they
  are. Needs the party logic moved out of the phone's party screen into a part both use.
- B. Show the phone's party screen on the TV: quick, but made for touch; poor with a remote.
- C. A new TV-only party: most of the working code written twice.

## Design

1. **PartyHost** (new, `lib/features/karaoke/party_host.dart`): what `party_stage.dart` does that is not drawing. That is the flow, the
   reservations, the typed number, the idle pages, the BGV rotation, telling the TV what to show (mirror), the remote's asks, the
   get-ready call, ending with the recap, and the guest server's hooks. `PartyStage` keeps its look and uses a PartyHost; the phone
   party works as before (its ~90 tests must pass unchanged in meaning).
2. **TV party** (new, TV side): a PartyHost with the TV's own karaoke engine reached through a self-link (`TvKaraokeEngine` to
   127.0.0.1 with a token the TV gives itself), songs from the TV's song pack and MyKarMid, the TV's BGV/BGP, Score, Applause and Fonts, and
   the guest `PartyServer` on the TV's Wi-Fi address. A background video is given to the display as its file path (no copying on the
   same device).
3. **TV home:** a **Start a party** card. While it runs the TV shows the party as now (select screen with QR, next up, countdown, words,
   score, recap). The remote's **Menu** opens a small party menu: Invite (big QR), Scores, Skip song, Settings, End party.
4. **Settings on the TV:** the party settings that matter here (scoring, announce, countdown, get-ready, confetti, BGV rotation, lyric
   font) reachable from the party menu with the remote. On first start, the phone's party settings are copied once if the phone gave
   them (owner's call: copy from the owner's phone now, by adb).
5. **A phone connecting** to a TV with its own party running: the phone takes over as now, and the TV party ends (its queue is kept
   and offered again next time, as the phone's last queue is).
6. **Files:** copied now by adb from the owner's phone to the TV's `RemoteTunes` (DATA, MyKarMid, MyPacks, BGV, BGP, SF, Score,
   Applause, Fonts, Vocal Numbers). The TV is given all-files access once by adb.

## Decided by the owner

- Approach A; both the remote and guests' phones (QR page); files in the usual `RemoteTunes` layout; the builder's calls are fine.

## Left to the builder

- How PartyHost and PartyStage split exactly, the TV party menu's look, which settings appear on the TV, how the TV's self-token is kept.

## Order

1. PartyHost out of PartyStage (phone party unchanged; tests pass).
2. TV party on PartyHost with the self-link; Start a party on the TV home.
3. TV party menu and settings.
4. Try on the Smart TV Pro over adb (192.168.1.4), then release.
