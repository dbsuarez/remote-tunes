/// The settings of Karaoke, in tabs: the party, the lyrics (with a sample of them), the queue, the scores, the videos and the sound.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/pip.dart';

import 'karaoke_prefs.dart';
import 'melody_memory.dart';
import 'karaoke_session.dart' show karaokeWhenLockedKey;
import 'lyric_font.dart';
import 'lyric_look.dart';
import 'lyric_preview.dart';
import 'party_history.dart';
import 'party_recap.dart' show showLastPartyRecap;
import 'party_panels.dart';
import 'duet.dart';
import 'party_rules.dart';
import 'party_suggest.dart' show IdleKind;
import 'score_sound.dart';
import 'backdrop_picker.dart';
import 'last_queue.dart' show LastQueueMode;
import 'pack_capitals.dart';
import 'machine_numbers.dart';
import 'party_youtube_sheet.dart';
import 'stage_backdrop.dart';
import 'party_photo_store.dart';
import 'party_photos_screen.dart';

enum SettingsTab {
  party('Party', Icons.celebration_rounded),
  lyrics('Lyrics', Icons.lyrics_rounded),
  queue('Queue', Icons.queue_music_rounded),
  scoring('Scoring', Icons.star_rounded),
  videos('Videos', Icons.movie_rounded),
  sound('Sound', Icons.volume_up_rounded);

  const SettingsTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Opens the settings. [onSounds] opens the choice of sounds (the settings close first); [onLook] is told the words' effect was
/// changed (the open stage reads it again, so it does not save over it).
Future<void> showPartySettings(BuildContext context, PartyRules rules, {VoidCallback? onSounds, VoidCallback? onLook}) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: Dialog(
          insetPadding: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860, maxHeight: 680),
            child: _Settings(
              rules: rules,
              onLook: onLook,
              onSounds: onSounds == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      onSounds();
                    },
            ),
          ),
        ),
      ),
    );

class _Settings extends StatefulWidget {
  const _Settings({required this.rules, this.onSounds, this.onLook});

  final PartyRules rules;
  final VoidCallback? onSounds;
  final VoidCallback? onLook;

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  SettingsTab _tab = SettingsTab.party;

  /// The folders of background videos there are.
  late final List<String> _videos = StageBackdrop.bgvVideos();
  late final List<String> _folders = {for (final v in _videos) StageBackdrop.folderOf(v)}.toList()..sort();

  bool _startParty = true;
  bool _melody = true;
  bool _even = true;
  bool _capitals = true;
  bool _remaking = false;

  Future<void> _remakeCapitals() async {
    if (_remaking) return;
    setState(() => _remaking = true);
    await remakePackCapitals();
    if (mounted) setState(() => _remaking = false);
  }
  bool _locked = false;

  /// How long the kept party photos stay.
  PhotoKeep _photoKeep = PhotoKeep.forever;

  /// This phone has the small window (picture in picture).
  bool _pipHas = false;
  bool _tvBgv = true;
  bool _tvSend = false;
  bool _tvScroll = false;
  String _score = '';
  /// The pick for each level of the sound after the score.
  final Map<CheerLevel, String> _cheers = {};

  /// The stage's look, for how the lines come in (kept with the background: see `StageBackdrop`).
  StageBackdrop? _look;

  static const _effects = [
    (LyricEffect.fadeRise, 'Rise and fade'),
    (LyricEffect.none, 'No effect'),
    (LyricEffect.fade, 'Fade'),
    (LyricEffect.slide, 'Slide in'),
    (LyricEffect.zoom, 'Grow'),
    (LyricEffect.drop, 'Drop'),
  ];

  Future<void> _effect(LyricEffect e) => _setLook((b) => b.copyWith(effect: e));

  /// Changes the stage's look (read fresh, so the background chosen elsewhere stays), keeps it and tells the open stage.
  Future<void> _setLook(StageBackdrop Function(StageBackdrop b) change) async {
    final b = change(await StageBackdrop.load());
    await b.save();
    if (!mounted) return;
    setState(() => _look = b);
    widget.onLook?.call();
  }

  @override
  void initState() {
    super.initState();
    StageBackdrop.load().then((b) {
      if (mounted) setState(() => _look = b);
    });
    photoKeep().then((k) {
      if (mounted) setState(() => _photoKeep = k);
    });
    Pip.available().then((has) async {
      if (has) await Pip.load();
      if (mounted) setState(() => _pipHas = has);
    });
    StageBackdrop.loadBgvChoice().then((_) {
      if (mounted) setState(() {});
    });
    startInPartyMode().then((v) async {
      var locked = false;
      try {
        locked = (await SharedPreferences.getInstance()).getBool(karaokeWhenLockedKey) ?? false;
      } catch (_) {}
      final tv = await tvBgvSettings();
      final scroll = (await tvLook())['l'] == StageLayout.scroll.name;
      final score = await chosenScoreSound();
      final cheers = {for (final l in CheerLevel.values) l: await l.sounds.chosen()};
      final melody = await melodyAtStart();
      final even = await evenLoudness();
      final capitals = await packCapitalsOn();
      if (mounted) {
        setState(() {
          _melody = melody;
          _even = even;
          _capitals = capitals;
          _score = score;
          _cheers.addAll(cheers);
          _startParty = v;
          _locked = locked;
          _tvBgv = tv.use;
          _tvSend = tv.send;
          _tvScroll = scroll;
        });
      }
    });
  }

  String _labelOf(SoundFolder source, String choice, String folderName) {
    if (choice == scoreSoundNone) return 'None';
    final path = source.pathFor(choice);
    if (path == null) return 'No sounds in RemoteTunes/$folderName';
    final name = path.split('/').last;
    if (name == choice) return name;
    return source.hints.any(name.toLowerCase().contains) ? '$name (by its name)' : '$name (first one)';
  }

  String get _scoreLabel => _labelOf(scoreSounds, _score, 'Score');

  /// What a level plays: its file, none, or the level below's.
  String _levelLabel(CheerLevel level) {
    final choice = _cheers[level] ?? '';
    if (choice == scoreSoundNone) return 'None';
    final path = level.pathFor(choice);
    if (path == null) return level.index < CheerLevel.good.index ? 'The one of the level below' : 'No sound for it in RemoteTunes/Applause';
    return path.split('/').last;
  }

  /// A choice of one of the sounds of a folder (with a button to listen to each), or none. Returns what was picked.
  Future<String?> _pickSound(String title, SoundFolder source, String current, {String? inUse}) async {
    final files = source.files();
    final using = inUse ?? (current != scoreSoundNone ? source.pathFor(current)?.split('/').last : null);
    final preview = ScoreSound(source: source);
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final name in files)
            ListTile(
              key: Key('score-$name'),
              leading: Icon(name == using ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: partyPink),
              title: Text(name),
              trailing: IconButton(
                key: Key('score-play-$name'),
                tooltip: 'Listen',
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: () => preview.playFile('${source.folder}/$name'),
              ),
              onTap: () => Navigator.pop(context, name),
            ),
          if (files.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Put sounds (.mp3, .wav, .ogg, .m4a) in that folder of RemoteTunes.')),
          ListTile(
            key: const Key('score-none'),
            leading: Icon(current == scoreSoundNone ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: partyPink),
            title: const Text('None'),
            onTap: () => Navigator.pop(context, scoreSoundNone),
          ),
        ],
      ),
    );
    await preview.dispose();
    return picked;
  }

  Future<void> _pickScoreSound() async {
    final picked = await _pickSound('Score sound', scoreSounds, _score);
    if (picked == null) return;
    await scoreSounds.choose(picked);
    if (mounted) setState(() => _score = picked);
  }

  /// The sounds after the score, one per level: each opens its own pick.
  Future<void> _pickCheerSounds() => showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, redraw) => SimpleDialog(
            title: const Text('Sounds after the score'),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('As on a karaoke machine: once the number stands, a sound for how well it was sung. Found by their names in RemoteTunes/Applause (perfect, fanfare, applause, clap, try again), or picked here.'),
              ),
              for (final level in CheerLevel.values)
                ListTile(
                  key: Key('cheer-level-${level.name}'),
                  title: Text(level.label),
                  subtitle: Text(_levelLabel(level)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final current = _cheers[level] ?? '';
                    final path = current == scoreSoundNone ? null : level.pathFor(current);
                    final picked = await _pickSound('After ${level.label}', level.sounds, current, inUse: path?.split('/').last);
                    if (picked == null) return;
                    await level.sounds.choose(picked);
                    _cheers[level] = picked;
                    redraw(() {});
                    if (mounted) setState(() {});
                  },
                ),
            ],
          ),
        ),
      );

  Future<void> _set(String key, bool v) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, v);
    } catch (_) {}
  }

  Widget _tabs() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final t in SettingsTab.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('st-${t.name}'),
                avatar: Icon(t.icon, size: 18, color: Colors.white),
                label: Text(t.label),
                selected: _tab == t,
                showCheckmark: false,
                selectedColor: partyPink,
                onSelected: (_) => setState(() => _tab = t),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    const title = Text('SETTINGS', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700));
    final close = TextButton(key: const Key('ps-close'), onPressed: () => Navigator.pop(context), child: const Text('CLOSE'));
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
            // Held sideways, there is little height: one row for it all.
            child: Row(children: [if (wide) title else const Expanded(child: title), if (wide) Expanded(child: _tabs()), close]),
          ),
          if (!wide) Align(alignment: Alignment.centerLeft, child: _tabs()),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.rules,
              builder: (context, _) => LayoutBuilder(builder: (context, box) => _tab == SettingsTab.lyrics ? _lyrics(context, box) : _page(_rows(_tab))),
            ),
          ),
        ],
      );
  }

  /// What a tab holds, scrolling.
  Widget _page(List<Widget> rows) => SingleChildScrollView(
        key: ValueKey(_tab),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
      );

  /// The sample of the words stays in view: beside the choices, or above them on a narrow screen.
  Widget _lyrics(BuildContext context, BoxConstraints box) {
    // With the look chosen here, so a change of how the lines come in is seen at once.
    final preview = LyricPreview(key: const Key('lyric-preview'), backdrop: _look);
    if (box.maxWidth >= 560) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 0, 16), child: Center(child: preview))),
          Expanded(child: _page(_rows(SettingsTab.lyrics))),
        ],
      );
    }
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: preview),
      Expanded(child: _page(_rows(SettingsTab.lyrics))),
    ]);
  }

  PartyRules get rules => widget.rules;

  static const _help = TextStyle(color: Colors.white60);

  List<Widget> _rows(SettingsTab tab) => switch (tab) {
        SettingsTab.party => [
            _own('ks-start-party', 'Start on Party Mode', 'Opening Karaoke goes straight to the party screen. Off: the list of songs.', _startParty, karaokeStartPartyKey, (v) => _startParty = v),
            _own('ks-locked', 'Keep playing when the phone is locked', 'Off: the song waits until you come back.', _locked, karaokeWhenLockedKey, (v) => _locked = v),
            if (_pipHas)
              _chips('ks-pip', 'Small window when you leave the app', 'With no TV, the stage keeps playing in a small window over your other apps. Tap it to come back.', Pip.mode.value, const [(PipMode.auto, 'auto', 'When I press Home'), (PipMode.button, 'button', 'Only with the button'), (PipMode.off, 'off', 'Off')], (v) => unawaited(Pip.setMode(v))),
            _open('ps-name', Icons.badge_rounded, 'Party name', '${rules.partyName}. At the top of the guests\' page and the invitation.', _nameParty),
            _toggle('ps-announce', 'Announce the next singer', 'Before each song the stage shows "Next up: singer, song".', rules.announce, (v) => rules.announce = v),
            if (rules.announce) _toggle('ps-announce-speak', 'Say it aloud', 'A voice reads the announcement.', rules.announceSpeak, (v) => rules.announceSpeak = v),
            _toggle('ps-tv-sounds', 'Voice and sounds on the TV', 'With a TV, the announcement, the spoken numbers and the score sounds come from it. Off: from this phone.', rules.tvSounds, (v) => rules.tvSounds = v),
            _toggle('ps-countdown', 'Countdown', 'So the singer knows when to start.', rules.countdown, (v) => rules.countdown = v),
            if (rules.countdown) ...[
              _chips('ps-count-style', 'How it counts', 'Dots: as on a karaoke machine, dots above the first line go out one a second, the last as the singing starts. 3-2-1: big numbers above the words.', rules.countStyle, [for (final c in CountStyle.values) (c, c.name, c.label)], (v) => rules.countStyle = v),
              _toggle('ps-count-words', 'Count to the first word', 'The count ends when the singing starts. Off: a 3-2-1 comes before the music starts.', rules.countToWords, (v) => rules.countToWords = v),
              _toggle('ps-count-breaks', 'Count after long breaks', 'The count also comes before the words return after a stretch of music.', rules.countBreaks, (v) => rules.countBreaks = v),
            ],
            _toggle('ps-music-ring', 'Instrumental timer', 'While only music plays (before the first word, and in a long break), a ring in the corner counts down the seconds until the words.', rules.instrumentalTimer, (v) => rules.instrumentalTimer = v),
            _toggle('ps-get-ready', 'Call the next singer', 'Near the end of a song the next singer is told to get ready: on the screen, on the TV, on their own phone, and aloud with Say it aloud.', rules.getReady, (v) => rules.getReady = v),
            if (rules.getReady) _step('ps-get-ready-time', 'Call them', 'This long before the song ends.', rules.getReadySeconds, PartyRules.getReadyTimes, (v) => '$v s before', (v) => rules.getReadySeconds = v),
            _toggle('ps-break-card', 'The song again in a long break', 'In a long break in the singing, the song\'s name, the singer and who is next show again until the words come back.', rules.breakCard, (v) => rules.breakCard = v),
            if (rules.instrumentalTimer || rules.breakCard || (rules.countdown && rules.countBreaks)) _step('ps-break-length', 'A long break is', 'This long without words, or more.', rules.breakSeconds, PartyRules.breakTimes, (v) => '$v s', (v) => rules.breakSeconds = v),
            _step('ps-suggest', 'Idle screens after', 'With nothing typed for this long, the screens below take turns instead of "Select a Song". Any key or tap brings it back.', rules.suggestAfter, PartyRules.suggestTimes, (v) => v == 0 ? 'Never' : '$v s', (v) => rules.suggestAfter = v),
            if (rules.suggestAfter > 0) ...[
              _step('ps-idle-page', 'Each idle screen stays', 'Then the next one takes its place.', rules.idlePage, PartyRules.idlePageTimes, (v) => '$v s', (v) => rules.idlePage = v),
              Wrap(
                spacing: 8,
                children: [
                  for (final k in IdleKind.values)
                    FilterChip(
                      key: Key('ps-idle-${k.name}'),
                      label: Text(k.label),
                      selected: rules.idlePages.contains(k),
                      selectedColor: partyPink,
                      onSelected: (on) {
                        rules.idlePages = on ? {...rules.idlePages, k} : ({...rules.idlePages}..remove(k));
                        rules.changed();
                      },
                    ),
                ],
              ),
            ],
            _chips('ps-reserved-look', 'Songs reserved', 'How the top line of the stage shows how many songs wait: R and the number in the line\'s own letters (only while songs wait), or the karaoke machine\'s blue box.', rules.reservedLook, const [(ReservedLook.outline, 'outline', 'Like the words'), (ReservedLook.box, 'box', 'Blue box')], (v) => rules.reservedLook = v),
            _step('ps-hide', 'Hide the buttons', 'After this long without a touch. A tap on the screen shows them again.', rules.hideButtons, PartyRules.hideTimes, (v) => v == 0 ? 'Never' : '$v s', (v) => rules.hideButtons = v),
            _chips('ps-keymem', 'Remember key and speed', 'So the next time a song (or a singer) starts where it was left.', rules.keyMemory, const [(KeyMemoryMode.off, 'off', 'Off'), (KeyMemoryMode.song, 'song', 'Per song'), (KeyMemoryMode.singer, 'singer', 'Per singer')], (v) => rules.keyMemory = v),
            _toggle('ps-quiet', 'Quiet hours', 'At night the songs play softer and, if you want, guests cannot add songs. Off at first.', rules.quietOn, (v) => rules.quietOn = v),
            if (rules.quietOn) ...[
              _open('ps-quiet-from', Icons.bedtime_rounded, 'Quiet from', PartyRules.clock(rules.quietFrom), () => unawaited(_quietTime(true))),
              _open('ps-quiet-to', Icons.wb_sunny_rounded, 'Quiet until', PartyRules.clock(rules.quietTo), () => unawaited(_quietTime(false))),
              _step('ps-quiet-volume', 'Volume in quiet hours', 'Of the usual volume.', rules.quietVolume, PartyRules.quietVolumes, (v) => '$v%', (v) => rules.quietVolume = v),
              _toggle('ps-quiet-songs', 'No new songs from guests', 'The songs waiting are still sung, and the host can still add songs.', rules.quietNoSongs, (v) => rules.quietNoSongs = v),
            ],
            _toggle('ps-photos', 'Photo collage', 'This phone or tablet takes 4 pictures of the singer with its front camera during each song, and shows them together when the song ends. Off at first.', rules.photos, (v) => rules.photos = v),
            if (rules.photos) _toggle('ps-photos-keep', 'Keep the photos', 'Each collage is saved in RemoteTunes/Party photos, a folder for each party. Off: guests can still get them during the party, then they are gone.', rules.keepPhotos, (v) => rules.keepPhotos = v),
            if (rules.photos && rules.keepPhotos)
              _chips('ps-photos-for', 'Keep them for', 'Older ones are deleted when a party starts.', _photoKeep, [for (final k in PhotoKeep.values) (k, k.name, k.label)], (v) {
                setState(() => _photoKeep = v);
                unawaited(setPhotoKeep(v));
              }),
            _open('ps-photos-manage', Icons.photo_library_rounded, 'Party photos', 'The kept collages: look, share, put in the Gallery, hide from guests or delete.', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PartyPhotosScreen()))),
            if (rules.photos) _toggle('ps-photos-text', 'Text on the collage', 'A strip under the pictures with the song, who sang it, the date and the party name. On at first.', rules.collageText, (v) => rules.collageText = v),
            if (rules.photos && rules.collageText) _collageLines(),
            if (rules.photos) _toggle('ps-photos-old', 'Guests see earlier parties\' photos', 'On their page, Photos also shows the kept photos of other parties. Off at first: only this party\'s.', rules.guestOldPhotos, (v) => rules.guestOldPhotos = v),
            _toggle('ps-sounds', 'Guest sounds', 'Guests can play a cheer or applause from their page while someone sings (on the TV when it has the sound). A few seconds apart for each guest.', rules.guestSounds, (v) => rules.guestSounds = v),
            if (rules.guestSounds) _toggle('ps-sounds-boo', 'Boo too', 'Adds a Boo button. Off at first: not every singer takes it well.', rules.guestBoo, (v) => rules.guestBoo = v),
            _chips('ps-duet', 'Duets take turns', '${rules.duetTurns.help} Make a song a duet from the queue (the people icon), or on the guests\' page.', rules.duetTurns, [for (final t in DuetTurns.values) (t, t.name, t.label)], (v) => rules.duetTurns = v),
            _open('ks-reports', Icons.flag_outlined, 'Reported songs', 'Songs that guests or you said were wrong, to fix later.', () => showReportedSongs(context)),
          ],
        SettingsTab.lyrics => [
            const LyricLookTiles(),
            if (_look case final look?) ...[
              const SizedBox(height: 8),
              const Text('How the lines come in'),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (e, label) in _effects)
                  ChoiceChip(
                    key: Key('ps-effect-${e.name}'),
                    label: Text(label),
                    selected: look.effect == e,
                    selectedColor: partyPink,
                    onSelected: (_) => unawaited(_effect(e)),
                  ),
              ]),
              const SizedBox(height: 12),
              const Text('How long a line stays after the next one starts'),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final ms in StageBackdrop.holdChoices)
                  ChoiceChip(
                    key: Key('ps-hold-$ms'),
                    label: Text(ms == 0 ? 'At once' : '${ms / 1000} s'),
                    selected: look.holdMs == ms,
                    selectedColor: partyPink,
                    onSelected: (_) => unawaited(_setLook((b) => b.copyWith(holdMs: ms))),
                  ),
              ]),
              const SizedBox(height: 12),
              const Text('How dark behind the words'),
              Slider(
                key: const Key('ps-dim'),
                value: look.dim,
                max: 0.9,
                // Shown as it moves; kept when let go.
                onChanged: (v) => setState(() => _look = look.copyWith(dim: v)),
                onChangeEnd: (v) => unawaited(_setLook((b) => b.copyWith(dim: v))),
              ),
              const Text('With the Original look, only the band behind the two lines is dark: the picture or video is seen as it is.', style: _help),
              const SizedBox(height: 8),
            ],
            ListTile(
              key: const Key('ks-lyric-font'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.text_fields_rounded),
              title: const Text('Lyrics font'),
              subtitle: FutureBuilder<String>(future: lyricFontLabel(), builder: (_, s) => Text('The letters of the words. ${s.data ?? ''}', style: _help)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await showLyricFontDialog(context);
                if (mounted) setState(() {});
              },
            ),
            _own('ks-tv-scroll', 'Whole song on the TV', 'Off: two rows of words on the TV. On: all the words, scrolling. It shows from the next song.', _tvScroll, karaokeTvScrollKey, (v) => _tvScroll = v),
          ],
        SettingsTab.queue => [
            SegmentedButton<QueueMode>(
              key: const Key('ps-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: QueueMode.fair, label: Text('Fair queue', key: Key('ps-mode-fair'))),
                ButtonSegment(value: QueueMode.normal, label: Text('Normal queue', key: Key('ps-mode-normal'))),
              ],
              selected: {rules.mode},
              onSelectionChanged: (v) => rules.setMode(v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                rules.mode == QueueMode.fair ? 'Everyone gets a turn before anyone sings again: whoever has sung fewest goes first.' : 'Songs are sung strictly in the order they were reserved.',
                key: const Key('ps-mode-help'),
                style: _help,
              ),
            ),
            _toggle('ps-ask-code', 'Party code in the address', 'Only those given the link or the QR code get in. Off: the address is the phone\'s alone, easy to type, and the same every party, but anyone on the same Wi-Fi can join. Turn it on with Wi-Fi that strangers use.', rules.askCode, (v) => rules.askCode = v),
            _toggle('ps-lock', 'Lock the room', 'No new guests can join. Those already here can go on. It opens again for the next party.', rules.locked, (v) => rules.locked = v),
            _step('ps-limit', 'Reservation limit', 'Songs one singer can have waiting.', rules.limit, const [-1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10], (v) => v < 0 ? 'No limit' : '$v', (v) => rules.limit = v),
            _step('ps-cooldown', 'Cooldown', 'Seconds to wait after singing before reserving again.', rules.cooldown, [for (var s = 0; s <= 300; s += 15) s], (v) => v == 0 ? 'None' : '$v s', (v) => rules.cooldown = v),
            _chips('ps-last-queue', 'The last queue', 'When the app closed during a party (an update, or Android stopping it), the songs that were waiting can come back at the next party.', rules.lastQueue, const [(LastQueueMode.ask, 'ask', 'Ask'), (LastQueueMode.always, 'always', 'Always bring back'), (LastQueueMode.never, 'never', 'Never')], (v) => rules.lastQueue = v),
            _toggle('ps-dups', 'Prevent duplicates', 'A singer cannot reserve the same song twice.', rules.preventDuplicates, (v) => rules.preventDuplicates = v),
            _toggle('ps-first', 'Allow FIRST', 'The host can put a song at the front of the queue.', rules.allowFirst, (v) => rules.allowFirst = v),
            _toggle('ps-remove', 'Guests can remove their songs', 'A guest can take their own waiting songs out.', rules.guestsRemove, (v) => rules.guestsRemove = v),
            _toggle('ps-singer-melody', 'Singers can change the melody', 'On their phone: when they reserve, and while they sing.', rules.singerMelody, (v) => rules.singerMelody = v),
            _toggle('ps-singer-tune', 'Singers can change the key and speed', 'On their phone, of the song they sing: up to 4 half steps higher or lower, and up to 15% faster or slower.', rules.singerTune, (v) => rules.singerTune = v),
            _toggle('ps-guest-stop', 'Guests can stop their own turn', 'Whoever sings can stop the song on their phone; the next one plays.', rules.guestsStop, (v) => rules.guestsStop = v),
            _toggle('ps-keep-saved', 'Remember guests\' saved songs', 'This phone keeps a copy of the songs guests saved, under their name, for when they come back.', rules.keepSaved, (v) => rules.keepSaved = v),
            _toggle('ps-share-lists', 'Guests can share lists', 'With each other, or with you: you are asked before one becomes a playlist.', rules.shareLists, (v) => rules.shareLists = v),
            _toggle('ps-youtube', 'YouTube songs', 'Guests can add karaoke videos from YouTube: a link, or a search.', rules.youtube, (v) => rules.youtube = v),
            _chips('ps-youtube-keep', 'Keep YouTube songs', 'In your Tube-oke list "Party songs", each one once, to choose from next time.', rules.youtubeKeep, const [(YoutubeKeep.sung, 'sung', 'When sung'), (YoutubeKeep.reserved, 'reserved', 'When reserved'), (YoutubeKeep.none, 'none', 'Never')], (v) => rules.youtubeKeep = v),
            _open('ps-youtube-key', Icons.key_rounded, 'YouTube key', 'To search YouTube from the party. Links work without it.', () async {
              await askYoutubeKey(context);
              rules.changed();
            }),
            _step('ps-port', 'Guest page port', 'The number after the address in the invite. Applies the next time the party starts; a busy one is skipped.', rules.port, PartyRules.ports, (v) => '$v', (v) => rules.port = v),
          ],
        SettingsTab.scoring => [
            _toggle('ps-scoring', 'Score the songs', 'Guests who are not singing give a score from 0 to 100.', rules.scoring, (v) => rules.scoring = v),
            _toggle('ps-auto', 'Auto score when no one votes', 'Otherwise no score is shown.', rules.autoScore, (v) => rules.autoScore = v),
            if (rules.autoScore)
              _chips('ps-level', 'How generous the auto score is', 'For a song sung to its end: Easy 85 to 99, Normal 80 to 99, Hard 60 to 89.', rules.scoreLevel, const [(ScoreLevel.easy, 'easy', 'Easy'), (ScoreLevel.normal, 'normal', 'Normal'), (ScoreLevel.hard, 'hard', 'Hard')], (v) => rules.scoreLevel = v),
            _step('ps-end-after', 'Music after the last words', 'How long the music plays on before it fades out. Silence at the end of a song is always skipped.', rules.endAfterWords, PartyRules.endTimes, (v) => v == 0 ? 'To the end' : '$v s', (v) => rules.endAfterWords = v),
            _step('ps-score-delay', 'Score shows after', 'How long after the song ends the score card comes.', rules.scoreDelay, PartyRules.scoreDelays, (v) => v == 0 ? 'At once' : '$v s', (v) => rules.scoreDelay = v),
            _chips('ps-score-style', 'How the score shows', 'Rolling digits: as on a karaoke machine, the digits spin and stop one by one. Count up: the number counts up from 00.', rules.scoreStyle, [for (final c in ScoreStyle.values) (c, c.name, c.label)], (v) => rules.scoreStyle = v),
            _chips('ps-score-count', 'How long the score takes', 'How long the digits spin, or the number takes to count up, before the score stands. With the drum roll: until the Score sound\'s crash, as on a karaoke machine.', rules.scoreCountMs, const [(PartyRules.scoreWithDrum, 'drum', 'With the drum roll'), (2400, 'quick', 'Quick'), (4000, 'slow', 'Slow'), (6000, 'slower', 'Slower')], (v) => rules.scoreCountMs = v),
            _step('ps-confetti', 'Confetti', 'How much falls after a score of 70 and up.', rules.confetti, PartyRules.confettiAmounts, (v) => switch (v) { 0 => 'Off', 30 => 'A little', 70 => 'Usual', 150 => 'Lots', _ => 'A storm' }, (v) => rules.confetti = v),
            if (rules.confetti > 0) ...[
              _step('ps-confetti-time', 'Confetti for', 'How long it keeps falling.', rules.confettiMs, PartyRules.confettiLengths, (v) => '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)} s', (v) => rules.confettiMs = v),
              _toggle('ps-confetti-always', 'Confetti for every score', 'Not only for 70 and up: everyone gets some.', rules.confettiAlways, (v) => rules.confettiAlways = v),
            ],
            _toggle('ps-top-voted', 'Top scores: from guests only', 'Off: scores the app makes up count too.', rules.topVotedOnly, (v) => rules.topVotedOnly = v),
            ListTile(
              key: const Key('ps-last-party'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.celebration_rounded),
              title: const Text('Last party'),
              subtitle: const Text('The recap shown when the last party ended: the star, the best song, who sang the most.', style: TextStyle(color: Colors.white60)),
              onTap: () => showLastPartyRecap(context),
            ),
            const _ClearScores(),
          ],
        SettingsTab.videos => [
            _toggle('ps-bgv', 'Rotate the BGV', 'The videos in RemoteTunes/BGV take turns behind the words.', rules.bgvRotate, (v) => rules.bgvRotate = v),
            if (rules.bgvRotate) _step('ps-bgv', 'Change', 'How long a video stays.', rules.bgvEvery, PartyRules.bgvTimes, (v) => v == 0 ? 'Each song' : (v < 60 ? '$v s' : '${v ~/ 60} min'), (v) => rules.bgvEvery = v),
            if (_videos.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Videos that take turns'),
              const Text('Tap a folder to leave it out or put it back. One that is showing goes at once; the TV changes with the next song.', style: _help),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final folder in _folders)
                    () {
                      final inside = [for (final v in _videos) if (StageBackdrop.folderOf(v) == folder) v];
                      final on = StageBackdrop.onlyChosen(inside).length;
                      final name = folder.isEmpty ? 'Other' : folder;
                      return FilterChip(
                        key: Key('ps-folder-$folder'),
                        label: Text(on == 0 || on == inside.length ? '$name (${inside.length})' : '$name ($on of ${inside.length})'),
                        selected: on > 0,
                        selectedColor: partyPink,
                        onSelected: (v) => _include(StageBackdrop.includeFolder(folder, v)),
                      );
                    }(),
                ],
              ),
              _open('ps-choose-videos', Icons.checklist_rounded, 'Choose videos one by one', '${StageBackdrop.onlyChosen(_videos).length} of ${_videos.length} take turns.', _chooseVideos),
            ],
            _own('ks-tv-bgv', 'Background on the TV', 'The video (BGV) or picture (BGP) behind the words on this phone shows behind them on the TV too. Off: the TV keeps its own background.', _tvBgv, karaokeTvBgvKey, (v) => _tvBgv = v),
            if (_tvBgv) _own('ks-tv-bgv-send', 'Send them to the TV', 'Off: the TV plays each video or picture from the phone as it goes. On: the TV first keeps a copy (the first time takes longer, then it needs no Wi-Fi).', _tvSend, karaokeTvBgvSendKey, (v) => _tvSend = v),
          ],
        SettingsTab.sound => [
            if (MachineNumbers.current case final m?)
              _toggle('ps-machine-numbers', 'Type ${m.name} numbers', 'The keypads take the ${m.name} numbers guests know from a Platinum songbook, not ours. Songs that have no ${m.name} number are found by searching.', rules.machineNumbers, (v) => rules.machineNumbers = v),
            _switch('ks-pack-capitals', 'Song names with capitals', 'A capital letter on each word of the song pack\'s titles and artists ("How Do I Live Without You"). Only how they show: the pack is not changed.', _capitals, (v) {
              setState(() => _capitals = v);
              unawaited(setPackCapitals(v));
            }),
            // The names are made once and kept; this makes them again (they are also made again by themselves when a pack changes).
            if (_capitals)
              _open('ks-pack-capitals-again', Icons.refresh_rounded, _remaking ? 'Making the names again…' : 'Make the names again',
                  'The names with capitals are made once and kept. Make them again if some do not look right.', _remakeCapitals),
            _chips('ps-melody-on', 'Melody when on', 'How loud the guide melody is when it is turned on: by the MELODY key, for a singer who wants it, or as songs start. Steps: each press of MELODY one step louder.', rules.melodyOn, const [(25, '25', '25%'), (50, '50', '50%'), (75, '75', '75%'), (100, '100', '100%'), (0, 'steps', 'Steps')], (v) => rules.melodyOn = v),
            _own('ks-melody', 'Melody', 'Songs start with the instrument that plays the tune you sing. Off: only the band plays and the singer carries the tune. The MELODY key turns it on or off during a song (hold it to choose the instrument).', _melody, karaokeMelodyKey, (v) => _melody = v),
            _own('ks-even', 'Even out the loudness', 'Songs written louder than most are turned down to the same loudness as the others. Off: each song plays as loud as it was written.', _even, evenLoudnessKey, (v) => _even = v),
            if (widget.onSounds != null) _open('ks-sounds', Icons.piano_rounded, 'Sounds', 'The sound font the songs are played with.', widget.onSounds!),
            _chips('ps-speak', 'Keypad voice', 'Says each number as you type it. "When idle" stays quiet while a song plays or waits.', !rules.speakNumbers ? 'off' : (rules.speakAlways ? 'always' : 'idle'), const [('idle', 'idle', 'When idle'), ('always', 'always', 'Always'), ('off', 'off', 'Off')], (v) {
              rules.speakNumbers = v != 'off';
              rules.speakAlways = v == 'always';
            }),
            _open('ks-score-sound', Icons.celebration_rounded, 'Score sound', _scoreLabel, _pickScoreSound),
            _open('ks-cheer-sound', Icons.celebration_outlined, 'Sounds after the score', 'One for each level: ${[for (final l in CheerLevel.values) '${l.label}: ${_levelLabel(l)}'].join('; ')}.', _pickCheerSounds),
          ],
      };

  /// Asks for a name: empty means [hint] (what is used then).
  Future<String?> _askName(String title, String now, String hint, String key) async {
    var name = now;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 320,
            child: TextFormField(
              key: Key('$key-field'),
              initialValue: name,
              autofocus: true,
              maxLength: 30,
              decoration: InputDecoration(hintText: hint),
              onChanged: (v) => name = v,
              onFieldSubmitted: (_) => Navigator.pop(ctx, true),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
            TextButton(key: Key('$key-ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
          ],
        ),
      ),
    );
    return ok == true ? name.trim() : null;
  }

  Future<void> _nameParty() async {
    final name = await _askName('Party name', rules.partyName == rules.nameDefault ? '' : rules.partyName, rules.nameDefault, 'ps-name');
    if (name == null) return;
    rules.partyName = name.isEmpty ? rules.nameDefault : name;
    rules.changed();
    if (mounted) setState(() {});
  }

  Future<void> _include(Future<void> change) async {
    await change;
    rules.changed();
    if (mounted) setState(() {});
  }

  Future<void> _chooseVideos() async {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => BackdropPicker(
        files: _videos,
        root: StageBackdrop.defaultBgvFolder,
        title: 'Videos that take turns',
        emptyText: '',
        video: true,
        listKey: 'bgv-turns',
        isOn: StageBackdrop.takesTurns,
        onToggle: (path, on) => _include(StageBackdrop.includeVideo(path, on, _videos)),
      ),
    ));
  }

  Widget _switch(String key, String label, String help, bool value, ValueChanged<bool> on) => SwitchListTile(
        key: Key(key),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(help, style: _help),
        value: value,
        activeThumbColor: partyPink,
        onChanged: on,
      );

  /// Sets when the quiet hours start ([from]) or end.
  Future<void> _quietTime(bool from) async {
    final now = from ? rules.quietFrom : rules.quietTo;
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60));
    if (picked == null || !mounted) return;
    setState(() {
      final m = picked.hour * 60 + picked.minute;
      from ? rules.quietFrom = m : rules.quietTo = m;
    });
    rules.changed();
  }

  /// A switch of the party's rules.
  Widget _toggle(String key, String label, String help, bool value, ValueChanged<bool> on) => _switch(key, label, help, value, (v) {
        on(v);
        rules.changed();
      });

  /// A switch of Karaoke as a whole, kept under [pref].
  Widget _own(String key, String label, String help, bool value, String pref, ValueChanged<bool> on) => _switch(key, label, help, value, (v) {
        setState(() => on(v));
        _set(pref, v);
      });

  /// A number that goes through [all] with a minus and a plus.
  Widget _step(String key, String label, String help, int now, List<int> all, String Function(int) show, ValueChanged<int> on) {
    void to(int by) {
      final i = all.indexOf(now);
      on(all[(i < 0 ? 0 : i + by).clamp(0, all.length - 1)]);
      rules.changed();
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(help, style: _help),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(key: Key('$key-minus'), icon: const Icon(Icons.remove_circle_outline_rounded), onPressed: () => to(-1)),
        SizedBox(width: 64, child: Text(show(now), key: Key('$key-value'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
        IconButton(key: Key('$key-plus'), icon: const Icon(Icons.add_circle_outline_rounded), onPressed: () => to(1)),
      ]),
    );
  }

  Widget _chips<T>(String key, String label, String help, T now, List<(T, String, String)> all, ValueChanged<T> on) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Text(help, style: _help.copyWith(fontSize: 13)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final (value, id, name) in all)
                  ChoiceChip(
                    key: Key('$key-$id'),
                    label: Text(name),
                    selected: now == value,
                    showCheckmark: false,
                    selectedColor: partyPink,
                    onSelected: (_) {
                      on(value);
                      rules.changed();
                    },
                  ),
              ],
            ),
          ],
        ),
      );

  /// Which lines the collage's text has: each on or off (at least one stays on).
  Widget _collageLines() {
    final lines = [
      ('song', 'Song', rules.collageSong, (bool v) => rules.collageSong = v),
      ('singer', 'Who sang', rules.collageSinger, (bool v) => rules.collageSinger = v),
      ('date', 'Date', rules.collageDate, (bool v) => rules.collageDate = v),
      ('app', 'Party name', rules.collageApp, (bool v) => rules.collageApp = v),
    ];
    final on = lines.where((l) => l.$3).length;
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Wrap(
        spacing: 8,
        children: [
          for (final (id, name, value, set) in lines)
            FilterChip(
              key: Key('ps-photos-text-$id'),
              label: Text(name),
              selected: value,
              selectedColor: partyPink,
              onSelected: value && on == 1
                  ? null
                  : (v) {
                      setState(() => set(v));
                      rules.changed();
                    },
            ),
        ],
      ),
    );
  }

  /// A line that opens something else.
  Widget _open(String key, IconData icon, String label, String help, VoidCallback on) => ListTile(
        key: Key(key),
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
        subtitle: Text(help, style: _help),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: on,
      );
}

/// Forgets the top scores and what was sung.
class _ClearScores extends StatelessWidget {
  const _ClearScores();

  @override
  Widget build(BuildContext context) => ListTile(
        key: const Key('ps-clear-scores'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.delete_outline_rounded),
        title: const Text('Clear the scores'),
        subtitle: const Text('The top scores and the songs sung at past parties.', style: TextStyle(color: Colors.white60)),
        onTap: () async {
          final yes = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Clear the scores?'),
              content: const Text('All top scores and the list of songs sung are deleted. This cannot be undone.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(key: const Key('ps-clear-scores-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
              ],
            ),
          );
          if (yes == true) await PartyHistory.forgetAll();
        },
      );
}
