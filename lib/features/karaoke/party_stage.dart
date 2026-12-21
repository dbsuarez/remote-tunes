/// The karaoke party screen, laid out like a karaoke box: the stage picture fills the screen; "Select a Song" and the number
/// typed show in the middle; the host panel slides in from the left, the song keypad (or the invitation with its QR code)
/// from the right. Songs are reserved from the keypad, the host panel or the guests' phones, and play one after the other.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/pip.dart';
import '../../core/screen_awake.dart';
import '../tv/tv_karaoke_engine.dart';
import 'backdrop_picker.dart';
import 'lyric_font.dart';
import 'lyric_look.dart';
import 'karaoke_engine.dart';
import 'instrumental_ring.dart';
import 'karaoke_playlists.dart';
import 'karaoke_keypad.dart' show ReservationsSheet;
import 'karaoke_intake.dart' show customNumberOf;
import 'karaoke_library.dart' show songNameOf;
import 'karaoke_reservations.dart';
import 'lyric_stage.dart';
import 'melody_controls.dart';
import 'karaoke_session.dart';
import 'party_admin.dart';
import 'party_flow.dart';
import 'guest_sounds.dart';
import 'collage_caption.dart';
import 'party_mp3s.dart' show Mp3Source, isPartyMp3;
import 'party_photos.dart';
import 'party_photo_store.dart';
import 'karaoke_prefs.dart' show guestsJoinAtOnce;
import 'party_invite.dart';
import 'direct_connect.dart';
import 'party_lock.dart';
import 'party_panels.dart';
import 'party_rules.dart';
import 'party_server.dart';
import 'party_history.dart';
import 'party_recap.dart';
import 'party_suggest.dart';
import 'party_texts.dart';
import 'party_tv.dart';
import 'party_video.dart';
import 'party_youtube.dart';
import 'party_youtube_sheet.dart';
import 'score_card.dart';
import 'song_reports.dart';
import 'voice_numbers.dart';
import 'machine_numbers.dart';
import 'soundfont_store.dart';
import 'stage_backdrop.dart';
import '../../core/app_orientation.dart';

enum _Side { none, keypad, join }

class PartyStageScreen extends StatefulWidget {
  /// How many party screens are on show (not a TV's hidden one): the home-screen icons leave a running party alone.
  static int showing = 0;

  const PartyStageScreen({
    super.key,
    required this.engine,
    required this.store,
    required this.reservations,
    required this.rules,
    required this.server,
    required this.songs,
    this.pickFile,
    this.onNow,
    this.port = 8080,
    this.bgvList = StageBackdrop.bgvVideos,
    this.photographer,
    this.speakDigit,
    this.playScore,
    this.onSounds,
    this.connectTv,
    this.linkedTv,
    this.playlists,
    this.speak,
    this.voiceDone,
    this.youtube,
    this.makeVideo,
    this.makeAudio,
    this.playCheer,
    this.announceFor = const Duration(seconds: 3),
    this.cheerAfter = const Duration(milliseconds: 2400),
    this.afterScore = const Duration(seconds: 9),
    this.holdQueue = false,
    this.headless = false,
    this.control,
    this.onClose,
    this.recapFor = const Duration(seconds: 25),
  });

  /// The party runs without drawing anything (a TV's own party: the TV's screens show it, see tv_party.dart). The guests can join at
  /// once, ending asks nothing here (the TV asks) and closing is [onClose], after the recap has been on the TV for [recapFor].
  final bool headless;

  /// What the TV's party menu can do (filled while the party runs).
  final PartyStageControl? control;
  final VoidCallback? onClose;
  final Duration recapFor;

  /// The queue was brought back from the last party: it waits for Start the queue.
  final bool holdQueue;

  final KaraokeEngine engine;
  final SoundfontStore store;
  final KaraokeReservations reservations;
  final PartyRules rules;
  final PartyServer server;

  /// Every song the party can sing.
  final List<PartySong> songs;
  final Future<String?> Function(Set<String> extensions, String title)?
  pickFile;

  /// Told which song is being sung (null: none), for the guests' page.
  final ValueChanged<String?>? onNow;
  final int port;

  /// The background videos that take turns when the BGV is set to rotate (a test gives its own).
  final List<String> Function() bgvList;

  /// Takes the pictures of the photo collage (a test gives its own).
  final PartyPhotographer? photographer;

  /// Opens the choice of sounds, from the settings (null: not offered).
  final VoidCallback? onSounds;

  /// The saved playlists, to drop into the queue as a set list (null: not offered).
  final KaraokePlaylists? playlists;

  /// Says the announcement aloud (the phone's voice; a test passes its own) and plays the cheer after a good score.
  final Future<void> Function(String text)? speak;
  final Future<void> Function(int score)? playCheer;

  /// Waits until the phone's voice is done talking (true: it was talking). A test passes its own.
  final Future<bool> Function()? voiceDone;

  /// How long "Next up" stays before the countdown, and how long after the score shows the cheer starts (the count-up takes about that).
  final Duration announceFor;
  final Duration cheerAfter;

  /// Finds a TV and connects to it (null: no TV button). The songs are then sung on the TV and what the stage shows between them too.
  final Future<TvKaraokeEngine?> Function(BuildContext context)? connectTv;

  /// The TV the music is linked to already (null: none): the party goes there as it opens.
  final TvKaraokeEngine? Function()? linkedTv;

  /// Says a digit aloud (null: the recordings in RemoteTunes/Vocal Numbers are played).
  final void Function(String digit)? speakDigit;

  /// Plays the sound of the score (a test passes its own; the app plays the one chosen in settings).
  final Future<void> Function()? playScore;

  /// The YouTube songs (null: not offered), and the player for them (null: YouTube's own).
  final PartyYoutube? youtube;
  final PartyVideo Function(String id)? makeVideo;

  /// Makes the player of an MP3 on this phone (a test has its own).
  final PartyVideo Function(String path, String file)? makeAudio;

  /// How long the score stays up before the next song starts.
  final Duration afterScore;

  @override
  State<PartyStageScreen> createState() => _PartyStageScreenState();
}

/// The party's doings for a menu that is not the stage's own (the TV's): set while the party runs, null otherwise.
class PartyStageControl {
  Future<void> Function()? end;
  Future<void> Function()? skip;
  bool Function(PartySong song)? reserve;
  String? Function()? joinUrl;

  /// The words' look and the background were changed elsewhere (the TV's menu): read again, so they are not saved over.
  Future<void> Function()? reloadBackdrop;
}

class _PartyStageScreenState extends State<PartyStageScreen>
    with StageBackdropHolder<PartyStageScreen> {
  late final Map<int, PartySong> _byNumber = {
    for (final s in widget.songs) s.number: s,
  };
  late final Map<String, PartySong> _byPath = {
    for (final s in widget.songs) s.path: s,
  };

  final _digits = ValueNotifier<String>('');

  /// The number the screen shows typed: the host's (this keypad, the remote) or, while they type nothing, a guest's from their
  /// phone ([_shownBy] is that guest's name), so the room sees what is being said aloud.
  final _shown = ValueNotifier<String>('');
  String? _shownBy;
  String _guestTyped = '';
  String? _guestBy;
  Timer? _guestEnd;

  /// A guest's keypad now has [typed] (empty: cleared or reserved). Gone from the screen after a while with no key.
  void _guestTyping(String who, String typed) {
    _guestEnd?.cancel();
    _guestTyped = typed;
    _guestBy = typed.isEmpty ? null : who;
    if (typed.isNotEmpty) _guestEnd = Timer(const Duration(seconds: 8), () => _guestTyping(who, ''));
    _showTyped();
  }

  void _showTyped() {
    if (!mounted) return;
    final host = _digits.value;
    _shownBy = host.isNotEmpty ? null : _guestBy;
    _shown.value = host.isNotEmpty ? host : _guestTyped;
  }
  final _awake = Completer<void>();

  /// The songs, one after the other; the TV they are sung on.
  late final PartyFlow _flow = PartyFlow(
    phone: widget.engine,
    tv: () => _tv.engine,
    store: widget.store,
    reservations: _res,
    rules: _rules,
    byPath: _byPath,
    history: _history,
    say: _say,
    onMoment: _moment,
    announceFor: widget.announceFor,
    cheerAfter: widget.cheerAfter,
    afterScore: widget.afterScore,
    onNow: widget.onNow,
    speak: widget.speak,
    voiceDone: widget.voiceDone,
    playScore: widget.playScore,
    playCheer: widget.playCheer,
    makeVideo: widget.makeVideo,
    mp3: widget.server.mp3,
    makeAudio: widget.makeAudio,
    onVideo: (id, {required bad}) {
      final yt = widget.youtube;
      if (yt == null) return;
      if (bad) {
        unawaited(yt.drop(id));
      } else if (_rules.youtubeKeep != YoutubeKeep.none) {
        unawaited(yt.keep(id));
      }
    },
  );
  late final PartyTv _tv = PartyTv(
    onChanged: _redraw,
    onAsked: _tvAsked,
    onLeft: (tv) => unawaited(_flow.carryOnFrom(tv)),
    say: _say,
  );

  bool _left = false;
  _Side _side = _Side.none;
  bool _chrome = true;
  Timer? _chromeTimer;

  // The idle pages: seconds the select screen has been left alone (or the page has shown), which page is on (null: none).
  int _idle = 0;
  Timer? _idleTimer;
  IdleKind? _idleKind;
  final ValueNotifier<IdlePage?> _suggest = ValueNotifier(null);
  final _history = PartyHistory();

  /// When the party began, and how many songs the history had then: the recap is about what came after.
  final _openedAt = DateTime.now();
  int? _historyFrom;
  bool _recapOnTv = false;

  /// Where guests join (null: nobody is invited yet).
  String? _joinAt;

  /// Something the stage shows has changed.
  void _redraw() {
    if (!mounted) return;
    setState(() {});
    _mirror();
  }

  /// What the screen does at each step of a song.
  void _moment(PartyMoment moment) {
    if (moment == PartyMoment.ended) {
      _endPhotos();
      return _infoTimer?.cancel();
    }
    if (!mounted) return;
    switch (moment) {
      case PartyMoment.opening:
        _clearCollage();
        _touched();
        _chrome = true;
        _armHide();
      case PartyMoment.opened:
        if (_rules.bgvRotate && (_rules.bgvEvery == 0 || _bgvDue) && !_camera) _rotateBgv();
        _bgvDue = false;
      case PartyMoment.singing:
        _beginPhotos();
        _startInfo();
        _armHide();
      case PartyMoment.score:
        _chrome = true;
        _armHide();
      case PartyMoment.ended:
    }
  }

  // ---- the photo collage (the setting; never on a TV) ----

  /// This party's folder of kept collages (in RemoteTunes/Party photos).
  final _photoFolder = partyFolderName(DateTime.now());
  late final _photos = widget.photographer ?? PartyPhotographer(folder: '$partyPhotosFolder/$_photoFolder');

  /// The guests' cheers.
  final _guestSounds = GuestSounds();

  Future<void> _guestSound(String sound) async {
    final file = await _guestSounds.fileFor(sound);
    if (file == null || !mounted) return;
    final tv = _tv.engine;
    if (tv != null && tv.makesSounds) return tv.playSound(file);
    await _guestSounds.playHere(file);
  }

  /// The pictures of the song being sung are being taken.
  bool _photosOn = false;

  /// How long the song has played (a pause does not count), for when the pictures are due.
  int _playedMs = 0;

  /// The collage being made, then shown at the end of the song.
  bool _collageComing = false;
  Uint8List? _collage;
  Timer? _collageTimer;

  void _beginPhotos() {
    _photosOn = false;
    if (widget.headless || !_rules.photos || _flow.song == null) return;
    final from = _flow.firstWordMs, to = _flow.lastWordMs;
    // A song with no words (from YouTube): between 20 seconds and 2 and a half minutes.
    _photos.begin(from ?? 20000, to ?? 150000);
    _playedMs = 0;
    _photosOn = true;
  }

  void _photoTick(int ms) {
    if (!_photosOn) return;
    if (!_rules.photos) {
      _photosOn = false;
      return _photos.stop();
    }
    if (_flow.playing) {
      _playedMs += ms;
      unawaited(_photos.tick(_playedMs));
    }
  }

  void _endPhotos() {
    if (!_photosOn) return;
    _photosOn = false;
    final title = _flow.song?.title ?? '';
    final singer = _rules.shownNow;
    _collageComing = true;
    final r = _rules;
    final CollageCaption words = (
      song: r.collageSong ? title : null,
      singer: r.collageSinger ? singer : null,
      at: r.collageDate ? DateTime.now() : null,
      app: r.collageApp ? r.partyName : null,
    );
    unawaited(_photos.end(keep: _rules.keepPhotos, singer: singer, title: title, caption: r.collageText ? (jpg) => captionCollage(jpg, words) : null).then((jpg) {
      _collageComing = false;
      if (!mounted || jpg == null) return;
      setState(() => _collage = jpg);
      _tv.engine?.tellCollage(jpg);
      // Guests can see it and keep it from their page, while the party lasts.
      final kept = _photos.lastFile;
      widget.server.photos.add(jpg, singer: singer, title: title, file: kept == null ? null : '$_photoFolder/$kept');
      // Gone after a while, even when no song follows.
      _collageTimer?.cancel();
      _collageTimer = Timer(const Duration(seconds: 15), _clearCollage);
    }, onError: (_) => _collageComing = false));
  }

  void _clearCollage() {
    _collageTimer?.cancel();
    if (_collage != null) _tv.engine?.tellCollage(null);
    if (_collage != null && mounted) setState(() => _collage = null);
    _collage = null;
  }

  /// The end of a song without a score stays while its collage is made and seen.
  Duration? _holdUnscored() => _photosOn || _collageComing || _collage != null ? const Duration(seconds: 8) : null;

  Widget _collageView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            key: const Key('party-collage'),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)]),
            child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(_collage!, gaplessPlayback: true)),
          ),
        ),
      );

  /// The TV is told what the stage shows.
  void _mirror() {
    // The recap stays on the TV until the party closes.
    if (!mounted || _tv.engine == null || _recapOnTv) return;
    String line(String path) {
      final s = _byPath[path];
      final by = _res.singerOf(path) == null && _res.partnerOf(path) == null ? null : _res.whoOf(path, _rules.hostName);
      final n = s?.number ?? customNumberOf(path);
      final name = s?.title ?? songNameOf(path);
      return '${n == null || n == 0 ? name : '${_num(n)}  –  $name'}${by == null ? '' : '  ($by)'}';
    }

    _tv.show(
      partyOnTv(_flow, typed: _shown.value, by: _shownBy, found: _songTyped(_shown.value), page: _suggest.value, ring: _flow.instrumental.value),
      // (The song's name is 'title' and 'artist': 't' is the kind of every message.)
    // The video or picture behind the words here shows behind them there too (the camera and the moving colours do not go: the
    // TV has its own).
      video: backdrop.kind == BackdropKind.video ? backdrop.path : null,
      picture: backdrop.kind == BackdropKind.picture ? backdrop.path : null,
      title: _flow.song?.title,
      waiting: [for (final p in _res.items) line(p)],
    );
  }

  /// The sound goes to a TV, or comes back to this phone. The song being sung goes on here; the next ones use the new sound.
  Future<void> _toTv() async {
    final connect = widget.connectTv;
    if (connect == null) return;
    if (_tv.engine != null) return _tv.letGo();
    final tv = await connect(context);
    if (tv == null || !mounted) {
      await tv?.release();
      return;
    }
    _tv.use(tv);
    // A song being sung moves to the TV, from where it is.
    unawaited(_flow.carryOnTo(tv));
  }

  /// What was pressed on the TV's remote that only the party can do.
  void _tvAsked(String what) {
    switch (what) {
      case 'next':
        unawaited(_flow.stop());
      case 'tempoUp':
        unawaited(_flow.tempo(1));
      case 'tempoDown':
        unawaited(_flow.tempo(-1));
      case 'keyUp':
        unawaited(_flow.key(1));
      case 'keyDown':
        unawaited(_flow.key(-1));
      case 'melody':
        unawaited(_flow.nextMelody());
      // The number keys of a keyboard on the TV: they type as the keypad does.
      case 'kdel':
        _delete();
      case 'kres':
        _reserveTyped(first: false);
      case final d when d.length == 6 && d.startsWith('digit') && '0123456789'.contains(d[5]):
        _press(d[5]);
    }
  }

  KaraokeReservations get _res => widget.reservations;
  PartyRules get _rules => widget.rules;

  @override
  void initState() {
    super.initState();
    // The MP3s the linked TV has its own copy of (marked on the guests' page).
    widget.server.mp3
      ?..tvHas = (() => _tv.engine?.mp3sOnTv)
      ..askTv = () {
        final tv = _tv.engine;
        tv?.askMp3s();
        return tv != null;
      };
    // The owner's words (RemoteTunes/Texts), read again when changed since the last party.
    if (Platform.isAndroid) {
      unawaited(loadPartyTexts().then((changed) {
        if (changed && mounted) setState(() {});
      }));
    }
    if (!widget.headless) {
      PartyStageScreen.showing++;
      AppOrientation.hold(this, AppOrientation.sideways);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    unawaited(ScreenAwake.during(() => _awake.future));
    _flow.held = widget.holdQueue;
    _rules.addListener(_changed);
    _res.addListener(_changed);
    _gifts = widget.server.shared.gifts.length;
    widget.server.shared.addListener(_given);
    unawaited(_rules.load().then((_) => _armHide()));
    unawaited(_startBgv());
    _syncRotation();
    _armHide();
    _digits.addListener(_touched);
    _digits.addListener(_showTyped);
    _flow.addListener(_redraw);
    _flow.getReady.addListener(_callGuest);
    for (final shown in [_shown, _flow.announcing, _flow.count, _flow.instrumental, _flow.pause, _flow.getReady, _suggest]) {
      shown.addListener(_mirror);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tv = mounted ? widget.linkedTv?.call() : null;
      if (tv != null) _tv.use(tv);
    });
    unawaited(LyricFont.ensureLoaded());
    unawaited(LyricLook.load());
    unawaited(_history.load().then((_) => _historyFrom ??= _history.all.length));
    widget.server.youtube = widget.youtube;
    widget.server.playlists = widget.playlists;
    widget.server.overview = _overview;
    widget.server.onSound = _guestSound;
    widget.server.onDigit = _sayDigit;
    widget.server.onTyped = _guestTyping;
    widget.server.onTuned = _say;
    widget.server.photos
      ..root = partyPhotosFolder
      ..current = _photoFolder;
    if (!widget.headless) unawaited(_photoHousekeeping());
    final yt = widget.youtube;
    unawaited(yt?.load().then((_) {
      for (final s in yt.saved()) {
        _byPath[s.path] = s;
      }
    }));
    // The guests' page: at once on the TV, and on a phone unless the host chose to open it only from Invite (a party kept from before reopens either way).
    unawaited(() async {
      final atOnce = widget.headless || await guestsJoinAtOnce();
      await (atOnce ? widget.server.start(wanted: widget.port) : widget.server.resume(wanted: widget.port));
    }().catchError((_) {}));
    widget.control
      ?..end = (() => _end(ask: false))
      ..skip = _flow.stop
      ..reserve = ((s) => _reserve(s))
      ..joinUrl = (() => _joinAt)
      ..reloadBackdrop = reloadBackdrop;
    widget.server.hostControl = PartyHostControl(
      togglePlay: _flow.togglePlay,
      stop: _flow.stop,
      playing: () => _flow.playing,
      volume: () => _flow.session?.volume ?? _savedVolume,
      setVolume: (v) async {
        _savedVolume = v;
        final s = _flow.session;
        // Between songs it is kept for the next one (the session reads it as it starts).
        if (s != null) return s.setVolume(v);
        try {
          await (await SharedPreferences.getInstance()).setDouble(KaraokeSession.volumeKey, v);
        } catch (_) {}
      },
      key: () => _flow.session?.key,
      changeKey: _flow.key,
      tempo: () => switch (_flow.session?.tempo) { final t? => ((t - 1) * 100).round(), null => null },
      changeTempo: _flow.tempo,
      background: _hostBackground,
      setBackground: _hostSetBackground,
      nextVideo: _hostNextVideo,
      melody: () => _flow.melody,
      setMelody: _flow.setMelody,
    );
    unawaited(SharedPreferences.getInstance().then((p) => _savedVolume = p.getDouble(KaraokeSession.volumeKey) ?? _savedVolume, onError: (_) => _savedVolume));
    _flow.holdUnscored = _holdUnscored;
    _idleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _photoTick(1000);
      _idleTick();
      _mirror();
    });
  }

  /// Something was typed or tapped: the idle page goes and the wait starts again.
  void _touched() {
    _idle = 0;
    _idleKind = null;
    if (_suggest.value != null) _suggest.value = null;
  }

  void _idleTick() {
    final waiting = _flow.idle && _shown.value.isEmpty;
    if (!waiting || _rules.suggestAfter == 0) {
      _touched();
      return;
    }
    if (++_idle < (_suggest.value == null ? _rules.suggestAfter : _rules.idlePage)) return;
    _idle = 0;
    // Asked now, for the next time round.
    if (!widget.server.running) {
      _joinAt = null;
    } else {
      // Not the address on the phone's own network: who looks at this page is not on it yet.
      final net = DirectConnect.instance.network;
      final directUrl = net == null ? '' : 'http://${net.ip}:${widget.server.port}${widget.server.joinPath}';
      unawaited(widget.server.urls().then((u) => _joinAt = u.where((a) => a != directUrl).firstOrNull).catchError((_) => _joinAt = null));
    }
    // The next page that has something to show.
    final from = _idleKind == null ? 0 : _idleKind!.index + 1;
    for (var i = 0; i < IdleKind.values.length; i++) {
      final kind = IdleKind.values[(from + i) % IdleKind.values.length];
      final page = _rules.idlePages.contains(kind) ? _idlePage(kind) : null;
      if (page == null) continue;
      _idleKind = kind;
      _suggest.value = page;
      return;
    }
    _touched();
  }

  /// The pages a guest's overview shows (the host chooses them with the stage's own).
  List<({IdleKind kind, IdlePage page})> _overview() => [
        for (final kind in const [IdleKind.tryThese, IdleKind.most, IdleKind.top, IdleKind.recent])
          if (_rules.idlePages.contains(kind))
            if (_idlePage(kind) case final page?) (kind: kind, page: page),
      ];

  /// The idle page of [kind] as it is now (null: it has nothing to show).
  IdlePage? _idlePage(IdleKind kind) {
    const most = IdlePage.most;
    IdleRow songRow(PartySong s, [String end = '']) => (n: s.number, shown: _rules.machineNumbers ? _num(s.number) : null, title: s.title, sub: s.artist, end: end);
    IdlePage? of(List<IdleRow> rows, {bool ranked = false}) => rows.isEmpty ? null : IdlePage(heading: kind.heading, rows: rows, ranked: ranked);
    List<IdleRow> placed(List<(String, String, String)> rows) => [for (var i = 0; i < rows.length; i++) (n: i + 1, shown: null, title: rows[i].$1, sub: rows[i].$2, end: rows[i].$3)];
    switch (kind) {
      case IdleKind.recent:
        return of([
          for (final p in {..._flow.recent, ..._history.recentPaths()})
            if (_byPath[p] case final s?) songRow(s),
        ].take(most).toList());
      case IdleKind.latest:
        return of(placed([for (final s in _history.latest(most)) (s.singer, s.title, '${s.score}')]), ranked: true);
      case IdleKind.singers:
        // One singer alone is no contest.
        final rows = _rules.leaderboard();
        if (rows.length < 2) return null;
        return of(placed([for (final r in rows.take(most)) (r.name, '${r.sung} ${r.sung == 1 ? 'song' : 'songs'}, best ${r.best}', '${r.average}')]), ranked: true);
      case IdleKind.top:
        return of(placed([for (final s in _history.top(most, votedOnly: _rules.topVotedOnly)) (s.singer, s.title, '${s.score}')]), ranked: true);
      case IdleKind.most:
        return of([
          for (final (:song, :times) in _history.mostSung(most * 2))
            if (_byPath[song.path] case final s?) songRow(s, '×$times'),
        ].take(most).toList());
      case IdleKind.tryThese:
        // With Reyna numbers on, only songs that have one: a guest can type what is shown.
        final m = _rules.machineNumbers ? MachineNumbers.current : null;
        final pool = m == null ? widget.songs : [for (final s in widget.songs) if (m.theirsOf(s.number).isNotEmpty) s];
        return of([for (final s in ([...pool]..shuffle(_random)).take(most)) songRow(s)]);
      case IdleKind.join:
        final at = _joinAt;
        return at == null ? null : IdlePage(heading: kind.heading, qr: at);
    }
  }

  @override
  void dispose() {
    if (!widget.headless) PartyStageScreen.showing--;
    unawaited(Pip.release(this));
    _collageTimer?.cancel();
    _photos.close();
    _rules.removeListener(_changed);
    _res.removeListener(_changed);
    widget.server.hostControl = null;
    widget.server.youtube = null;
    widget.server.playlists = null;
    widget.server.overview = null;
    widget.server.onSound = null;
    if (widget.server.onDigit == _sayDigit) widget.server.onDigit = null;
    if (widget.server.onTyped == _guestTyping) widget.server.onTyped = null;
    _guestEnd?.cancel();
    if (widget.server.onTuned == _say) widget.server.onTuned = null;
    unawaited(_guestSounds.dispose());
    widget.server.readyCall = null;
    widget.server.shared.removeListener(_given);
    _idleTimer?.cancel();
    _suggest.dispose();
    _digits.removeListener(_touched);
    _digits.removeListener(_showTyped);
    _chromeTimer?.cancel();
    _toastTimer?.cancel();
    _infoTimer?.cancel();
    _info.dispose();
    _rotateTimer?.cancel();
    unawaited(_voice?.dispose());
    _closeTimer?.cancel();
    widget.control
      ?..end = null
      ..skip = null
      ..reserve = null
      ..joinUrl = null
      ..reloadBackdrop = null;
    _flow.dispose();
    _tv.dispose();
    if (!widget.headless) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      AppOrientation.release(this);
    }
    _digits.dispose();
    _shown.dispose();
    if (!_awake.isCompleted) _awake.complete();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _nameVideos();
    // A reserved MP3 is measured for even loudness while it waits (once: it is kept), so it starts at once.
    for (final p in _res.items) {
      if (isPartyMp3(p)) unawaited(widget.server.mp3?.evenOf(p));
    }
    setState(() {});
    _syncRotation();
    _leaveOut();
    _flow.autoStart();
    _mirror();
  }

  final _kept = <String>{};

  /// The YouTube songs that were reserved get their names, and go in the list if that is wanted.
  void _nameVideos() {
    for (final path in _res.items) {
      // An MP3 reserved: its name, as the lists show it.
      if (isPartyMp3(path) && !_byPath.containsKey(path)) {
        if (widget.server.mp3?.known(path) case final s?) _byPath[path] = s;
        continue;
      }
      final id = ytIdOf(path);
      final yt = widget.youtube;
      if (id == null || yt == null || !_kept.add(id)) continue;
      if (yt.known(id) case final s?) _byPath[path] = s;
      if (_rules.youtubeKeep == YoutubeKeep.reserved) unawaited(yt.keep(id));
    }
  }

  /// The host adds a YouTube song.
  Future<void> _addVideo() => showPartyYoutube(context, widget.youtube!, onReserve: _reserve);

  // ---- rotating the background videos ----

  final _random = Random();
  Timer? _rotateTimer;
  (bool, int)? _rotating;

  /// The timer ran out: the video changes when the next song starts, never in the middle of one.
  bool _bgvDue = false;

  /// Starts or stops the timer that changes the video, as the settings say.
  void _syncRotation() {
    final now = (_rules.bgvRotate, _rules.bgvEvery);
    if (now == _rotating) return;
    _rotating = now;
    _rotateTimer?.cancel();
    _rotateTimer = null;
    if (now.$1 && now.$2 > 0) {
      _rotateTimer = Timer.periodic(
        Duration(seconds: now.$2),
        (_) {
          // With nothing playing the picture changes at once; during a song it waits.
          if (_camera) return;
          if (_flow.song == null) {
            _rotateBgv();
          } else {
            _bgvDue = true;
          }
        },
      );
    }
  }

  Set<String> _offSeen = StageBackdrop.bgvOff;

  /// A video left out in the settings goes at once, during a song too.
  void _leaveOut() {
    if (identical(_offSeen, StageBackdrop.bgvOff)) return;
    _offSeen = StageBackdrop.bgvOff;
    if (backdrop.kind != BackdropKind.video || StageBackdrop.takesTurns(backdrop.path ?? '')) return;
    _rotateBgv();
    if (!StageBackdrop.takesTurns(backdrop.path ?? '')) setState(() => backdrop = backdrop.copyWith(kind: BackdropKind.aurora));
    backdrop.save();
  }

  /// The stage does not open on a video that was left out.
  @override
  Future<StageBackdrop> keptBackdrop(bool portrait) async {
    final b = await super.keptBackdrop(portrait);
    await StageBackdrop.loadBgvChoice();
    return b.kind == BackdropKind.video && !StageBackdrop.takesTurns(b.path ?? '') ? b.copyWith(kind: BackdropKind.aurora) : b;
  }

  static const _lastBgvKey = 'party_bgv_last';

  /// The stage opens on a video other than the one it showed last time (with the rotation on), not always on the same first one.
  Future<void> _startBgv() async {
    await backdropLoaded;
    await _rules.load();
    await StageBackdrop.loadBgvChoice();
    if (!mounted || !_rules.bgvRotate || _camera) return;
    String? last;
    try {
      last = (await SharedPreferences.getInstance()).getString(_lastBgvKey);
    } catch (_) {}
    _rotateBgv(also: last);
  }

  /// Puts another video of the BGV folder behind the words (not the same as now; the choice kept for the stage is not changed).
  void _rotateBgv({String? also}) {
    if (!mounted) return;
    final all = StageBackdrop.onlyChosen(widget.bgvList());
    if (all.isEmpty) return;
    final others = all.where((p) => p != backdrop.path && p != also).toList();
    if (others.isEmpty) return;
    final next = others[_random.nextInt(others.length)];
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_lastBgvKey, next)).catchError((_) => false));
    setState(
      () => backdrop = backdrop.copyWith(kind: BackdropKind.video, path: next),
    );
  }

  /// The camera is behind the words: the videos do not take turns over it (the BGV button still changes to a video).
  bool get _camera => backdrop.kind == BackdropKind.camera;

  void _flipCamera() {
    _poke();
    changeBackdrop(backdrop.copyWith(path: backdrop.path == 'back' ? 'front' : 'back'));
  }

  /// Another video now (the owner asked: during a song too).
  void _nextBgv() {
    _poke();
    if (StageBackdrop.onlyChosen(widget.bgvList()).where((p) => p != backdrop.path).isEmpty) {
      return _say(widget.bgvList().length > 1 ? 'No other video is in the rotation (party settings, Videos).' : 'Put videos in RemoteTunes/BGV to change the background.');
    }
    _rotateBgv();
    backdrop.save();
    _mirror();
  }

  /// What is behind the words, for the host's page.
  ({String kind, String? video, List<String> videos}) _hostBackground() {
    String name(String p) => p.split(RegExp(r'[\\/]')).last;
    return (
      kind: switch (backdrop.kind) {
        BackdropKind.video => 'video',
        BackdropKind.aurora => 'colors',
        BackdropKind.camera => 'camera',
        _ => 'other',
      },
      video: backdrop.kind == BackdropKind.video && backdrop.path != null ? name(backdrop.path!) : null,
      videos: [for (final p in widget.bgvList()) name(p)],
    );
  }

  /// The host's page puts a video (by its file name), the moving colours or the camera behind the words.
  String? _hostSetBackground(String kind, String? video) {
    if (!mounted) return 'The stage is closed.';
    switch (kind) {
      case 'video':
        final path = widget.bgvList().where((p) => p.split(RegExp(r'[\\/]')).last == video).firstOrNull;
        if (path == null) return 'That video is not in RemoteTunes/BGV.';
        changeBackdrop(backdrop.copyWith(kind: BackdropKind.video, path: path, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0));
      case 'colors':
        changeBackdrop(backdrop.copyWith(kind: BackdropKind.aurora));
      case 'camera':
        changeBackdrop(backdrop.copyWith(kind: BackdropKind.camera, path: 'front'));
      default:
        return 'That background cannot be chosen.';
    }
    _mirror();
    return null;
  }

  /// Another video of the rotation, from the host's page.
  String? _hostNextVideo() {
    if (!mounted) return 'The stage is closed.';
    if (StageBackdrop.onlyChosen(widget.bgvList()).where((p) => p != backdrop.path).isEmpty) {
      return widget.bgvList().length > 1 ? 'No other video is in the rotation.' : 'Put videos in RemoteTunes/BGV to change the background.';
    }
    _rotateBgv();
    backdrop.save();
    _mirror();
    return null;
  }

  Future<void> _pickBgv() async {
    final chosen = await pickBackdropFile(
      context,
      files: widget.bgvList(),
      root: StageBackdrop.defaultBgvFolder,
      title: 'Background videos',
      emptyText: 'No videos found in ${StageBackdrop.defaultBgvFolder}. Put them there (folders inside are read too).',
      video: true,
      listKey: 'bgv-list',
      current: backdrop.kind == BackdropKind.video ? backdrop.path : null,
    );
    if (chosen == null || !mounted) return;
    changeBackdrop(backdrop.copyWith(kind: BackdropKind.video, path: chosen, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0));
    _mirror();
  }

  int _gifts = 0;

  /// A guest gave a list: the host is told.
  void _given() {
    final gifts = widget.server.shared.gifts;
    if (gifts.length > _gifts) _say(partyText('msg_gift', {'name': gifts.last.by, 'list': gifts.last.name}));
    _gifts = gifts.length;
  }

  String? _toast;
  Timer? _toastTimer;

  /// A short message at the top of the stage (what was reserved, why a song was refused).
  void _say(String text) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  // ---- the keypad ----

  PartySong? get _typed => _songTyped(_digits.value);

  /// The song typed [digits] stand for: our number, or another machine's when the owner's setting says so.
  PartySong? _songTyped(String digits) => digits.isEmpty
      ? null
      : _byNumber[ourNumberFor(int.parse(digits), machine: _rules.machineNumbers)];

  /// A song's number as the stage shows it (the other machine's while the keypad takes its numbers).
  String _num(int n) => shownNumber(n, machine: _rules.machineNumbers);

  VoiceNumbers? _voice;

  /// Nothing is playing, being scored or waiting.
  bool get _quiet =>
      _flow.idle && _res.isEmpty;

  void _press(String d) {
    // Six digits show; a seventh pushes the first one out (1234567 shows 234567).
    final typed = _digits.value + d;
    _digits.value = typed.length > 6
        ? typed.substring(typed.length - 6)
        : typed;
    _sayDigit(d);
  }

  /// Says a digit typed here or on a guest's phone. Unless asked for always, only while there is no song playing or queued (it
  /// would talk over the song).
  void _sayDigit(String d) {
    if (!mounted) return;
    if (_rules.speakNumbers && (_rules.speakAlways || _quiet)) {
      final voice = _voice ??= VoiceNumbers();
      final tv = _tv.engine;
      final onTv = _rules.tvSounds && tv != null && tv.makesSounds && voice.fileFor(d) != null;
      if (widget.speakDigit case final say?) {
        say(d);
      } else {
        unawaited(voice.speak(d, via: onTv ? tv.playSound : null));
      }
    }
  }

  void _delete() {
    if (_digits.value.isNotEmpty) {
      _digits.value = _digits.value.substring(0, _digits.value.length - 1);
    }
  }

  /// 000000: the hidden way to the admin (not on a TV).
  bool _admin() {
    if (widget.headless || _digits.value != PartyAdmin.code) return false;
    _digits.value = '';
    unawaited(showPartyAdmin(context));
    return true;
  }

  void _reserveTyped({required bool first}) {
    if (_admin()) return;
    if (_digits.value.isEmpty) return _say(partyText('msg_type_number'));
    final song = _typed;
    if (song == null) return _say(partyText('msg_no_song', {'number': _digits.value}));
    if (_reserve(song, first: first)) _digits.value = '';
  }

  /// Reserves [song] for the host's name. Returns false (and says why) when the rules do not allow it.
  bool _reserve(PartySong song, {bool first = false}) {
    final host = _rules.hostName;
    final problem = _rules.reserveProblem(host, song.path, isHost: true);
    if (problem != null) {
      _say(problem);
      return false;
    }
    // With nothing playing and nothing waiting, the song does not wait: it plays.
    if (_flow.idle && _res.isEmpty) {
      _res.reserve(song.path, by: host);
      _rules.addSinger(host);
      _say(partyText('msg_playing', {'title': song.title}));
      return true;
    }
    if (first && _rules.allowFirst) {
      _res.reserveFirst(song.path, by: host);
      _say('${song.title} plays next.');
    } else {
      final place = _res.reserve(song.path, by: host);
      _say(
        '${song.title} reserved (${place == 1 ? 'next' : 'number $place'}).',
      );
    }
    _rules.addSinger(host);
    return true;
  }

  Future<void> _playButton() async {
    if (_admin()) return;
    if (_flow.canPause) return _flow.togglePlay();
    final song = _typed;
    if (song != null) {
      _digits.value = '';
      return _flow.start(song.path);
    }
    if (_digits.value.isNotEmpty) {
      return _say(partyText('msg_no_song', {'number': _digits.value}));
    }
    // A second tap while a song is being got ready does not take the next one too.
    if (_flow.starting) return;
    final next = _res.next;
    if (next == null) {
      return _say(partyText('msg_type_or_reserve'));
    }
    await _flow.start(next);
  }

  Future<void> _list() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ReservationsSheet(reservations: _res, onPlay: _flow.start, labelOf: (p) => _byPath[p]?.title ?? (ytIdOf(p) == null ? songNameOf(p) : 'YouTube video')),
  );

  Future<void> _background() async {
    final chosen = await showModalBottomSheet<StageBackdrop>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BackdropSheet(
        current: backdrop,
        pickFile: widget.pickFile,
        portrait: false,
        twoLinesOnly: true,
        backgroundOnly: true,
      ),
    );
    if (chosen != null) {
      changeBackdrop(chosen);
    } else {
      unawaited(reloadBackdrop());
    }
  }

  // ---- the screen ----

  /// Starts the wait after which the buttons hide (the time in the settings; 0: they stay). While a panel is open they stay
  /// up, and the wait starts over.
  void _armHide() {
    _chromeTimer?.cancel();
    final secs = _rules.hideButtons;
    if (secs <= 0) return;
    _chromeTimer = Timer(Duration(seconds: secs), () {
      if (!mounted) return;
      if (_left || _side != _Side.none) return _armHide();
      setState(() => _chrome = false);
    });
  }

  /// The buttons show, and hide again after a while.
  void _wake() {
    if (!_chrome) setState(() => _chrome = true);
    _armHide();
  }

  void _poke() {
    _touched();
    // A tap on the stage, outside the panels, closes them.
    if (_left || _side != _Side.none) {
      setState(() {
        _left = false;
        _side = _Side.none;
      });
      _armHide();
      return;
    }
    _wake();
  }

  /// The link of the host's page, for a second phone.
  Future<void> _remote() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => PartyHostLinkSheet(server: widget.server, port: widget.port),
      );

  /// The saved playlists: one is dropped into the queue as a set list, or the waiting songs are saved as one.
  Future<void> _lists() => showPartyPlaylists(
        context,
        playlists: widget.playlists!,
        shared: widget.server.shared,
        onTake: widget.server.takeList,
        // (YouTube songs have a list of their own.)
        waiting: [for (final p in _res.items) if (ytIdOf(p) == null) p],
        labelOf: (p) => _byPath[p]?.title ?? songNameOf(p),
        onAdd: (paths) {
          var added = 0;
          for (final p in paths) {
            if (_res.reserve(p, by: _rules.hostName) > 0) added++;
          }
          if (added > 0) _rules.addSinger(_rules.hostName);
          _say(added == 0 ? partyText('msg_waiting_already') : partyText(added == 1 ? 'msg_added_one' : 'msg_added', {'count': added}));
        },
      );

  /// The host says the song being sung is wrong: it goes to the list of reported songs.
  void _report(String reason) {
    final song = _flow.song;
    if (song == null) return;
    unawaited(SongReports.instance.add(by: _rules.hostName, number: song.number, title: song.title, artist: song.artist, reason: reason));
    _say('Thanks, "${song.title}" is on the list to fix.');
  }

  Timer? _closeTimer;

  /// The songs' volume while none is playing (the host's page shows it).
  double _savedVolume = KaraokeSession.defaultVolume;

  Future<void> _end({bool ask = true}) async {
    // Karaoke only, with its switch on (the admin): only the one with the password ends the party.
    if (ask && !widget.headless && PartyAdmin.guardsEnd && !await askAdminPassword(context, why: 'Ending the party')) return;
    if (!mounted) return;
    final yes = !ask || widget.headless ? true : await showDialog<bool>(
      context: context,
      builder: (ctx) => Theme(
        data: partyTheme(ctx),
        child: AlertDialog(
          title: const Text('END SESSION?'),
          content: const Text(
            'The song stops, the queue is cleared and the guests are disconnected.',
          ),
          actions: [
            TextButton(
              key: const Key('end-no'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('KEEP GOING'),
            ),
            TextButton(
              key: const Key('end-yes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'END',
                style: TextStyle(color: Color(0xFFE53935)),
              ),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    await _flow.end();
    _res.clear();
    await widget.server.stop();
    unawaited(DirectConnect.instance.stop());
    // The night in one screen, on the phone and the TV, before everything is forgotten (and kept as the last party's).
    await _history.load();
    final tonight = _history.all.skip(_historyFrom ?? _history.all.length).toList();
    if (mounted && tonight.isNotEmpty) {
      final recap = PartyRecap.of(tonight, _rules.leaderboard(), from: _openedAt, to: DateTime.now());
      unawaited(recap.save());
      if (_tv.engine case final tv?) {
        _recapOnTv = true;
        // The TV says whose party it was and, on its own party, when it closes (it counts down; Back closes it at once).
        tv.tellParty({'kind': 'recap', ...recap.toJson(), 'name': _rules.partyName, if (widget.headless) 'closesIn': widget.recapFor.inSeconds});
      }
      if (!widget.headless) await showPartyRecap(context, recap);
    }
    _rules.reset();
    if (!mounted) return;
    if (!widget.headless) return Navigator.of(context).pop();
    // On a TV the recap stays a while, then the TV's home comes back.
    final shown = _recapOnTv;
    _closeTimer = Timer(shown ? widget.recapFor : Duration.zero, () => widget.onClose?.call());
  }

  void _back() {
    if (widget.headless) return;
    if (_left) return setState(() => _left = false);
    if (_side != _Side.none) return setState(() => _side = _Side.none);
    unawaited(_end());
  }

  /// The photos hidden from guests are read, and the old kept ones go as the owner chose (Keep the photos for).
  Future<void> _photoHousekeeping() async {
    final store = PartyPhotoStore.at(partyPhotosFolder);
    await store.hidden();
    final gone = await store.cleanUp(await photoKeep(), current: _photoFolder);
    if (gone.isNotEmpty) unawaited(PhotoActions.scan(gone));
  }

  /// The stage is in the small window: only the stage shows, with no buttons or panels.
  bool get _small => Pip.showing.value && Pip.wanted(this);

  /// Whether the small window was last asked for (the stage plays here) or let go (the songs are on a TV).
  bool? _pipAsked;

  /// The stage's size on the full screen (told by its [PipScaled]): the small window is made of that shape. Not the screen's:
  /// the screen can still be upright for a moment when the party opens, and the window would then be tall and mostly black.
  Size? _stageShape;

  void _pipSync(Size screen) {
    final want = _tv.engine == null;
    if (want == _pipAsked) return;
    _pipAsked = want;
    unawaited(want ? Pip.want(this, shape: _stageShape ?? screen) : Pip.release(this));
  }

  void _pipShape(Size stage) {
    _stageShape = stage;
    if (_pipAsked == true) unawaited(Pip.reshape(this, stage));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.headless) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(valueListenable: Pip.showing, builder: (context, _, __) => _screen(context));
  }

  Widget _screen(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final leftWidth = (size.width * 0.4).clamp(320.0, 460.0);
    final rightWidth = (size.width * 0.28).clamp(260.0, 360.0);
    final small = _small;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pipSync(size);
    });
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Row(
          children: [
            if (_left && !small)
              SizedBox(
                width: leftWidth,
                child: PartyHostPanel(
                  key: const Key('party-host-panel'),
                  rules: _rules,
                  reservations: _res,
                  songs: widget.songs,
                  songOf: (path) => _byPath[path],
                  now: _flow.now,
                  onReserve: (s) => _reserve(s),
                  onEnd: _end,
                  beforeSettings: () async => !PartyAdmin.kiosk || await askAdminPassword(context, why: 'Party settings'),
                  onSounds: widget.onSounds,
                  onLook: () => unawaited(reloadBackdrop()),
                  onReport: _report,
                  onTv: widget.connectTv == null ? null : _toTv,
                  onLists: widget.playlists == null ? null : _lists,
                  shared: widget.server.takeList == null ? null : widget.server.shared,
                  onRemote: _remote,
                  onYoutube: widget.youtube == null ? null : _addVideo,
                  tvName: _tv.engine?.tv,
                ),
              ),
            // (The same widgets with the small window or without: the video goes on.)
            // In the small window a tap anywhere brings the full screen back (nothing in the stage takes it: no keypad, no
            // buttons). Some phones give the small window no menu of their own once a tap has reached the app.
            Expanded(
              key: const ValueKey('party-stage-area'),
              child: GestureDetector(
                key: const Key('party-pip-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: small ? () => unawaited(Pip.expand()) : null,
                child: IgnorePointer(ignoring: small, child: PipScaled(on: small, onSize: _pipShape, child: Builder(builder: _stage))),
              ),
            ),
            if (_side == _Side.keypad && !small)
              SizedBox(
                width: rightWidth,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _res,
                    _rules,
                    if (_flow.session != null) _flow.session!,
                  ]),
                  builder: (_, __) => _keypad(),
                ),
              ),
            if (_side == _Side.join && !small)
              SizedBox(
                width: rightWidth,
                child: PartyJoinPanel(
                  key: const Key('party-join-panel'),
                  server: widget.server,
                  hostName: _rules.hostName,
                  name: _rules.partyName,
                  locked: _rules.locked,
                  port: widget.port,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Which instruments are the melody of the song being sung (for one where the app's guess is wrong).
  void _chooseMelody() {
    final s = _flow.session;
    if (s == null || s.loading) return;
    unawaited(showMelodyChooser(context, file: s.file, current: s.melodyChannels, onChoose: _flow.chooseMelody));
  }

  Widget _keypad() {
    final s = _flow.session;
    final key = s?.key ?? 0;
    final pct = s == null ? 0 : ((s.tempo - 1) * 100).round();
    return PartyKeypadPanel(
      keyText: key > 0 ? '+$key' : '$key',
      tempoText: pct == 0 ? '0' : (pct > 0 ? '+$pct%' : '$pct%'),
      canTune: s != null && !s.loading,
      onKey: _flow.key,
      onTempo: _flow.tempo,
      melody: _flow.melody,
      onMelody: () => unawaited(_flow.nextMelody()),
      onMelodyChoose: _chooseMelody,
      onDigit: _press,
      onDelete: _delete,
      onClear: () => _digits.value = '',
      onReserve: () => _reserveTyped(first: false),
      onFirst: _rules.allowFirst ? () => _reserveTyped(first: true) : null,
      onList: _list,
      onBackground: _background,
      onPlay: _playButton,
      onStop: _flow.stop,
      playing: _flow.playing,
      listCount: _res.length,
    );
  }

  Widget _stage(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // An MP3 has no session: its words and its name show as a karaoke song's do.
    final mp3 = _flow.video?.isMp3 ?? false;
    final s = _flow.session ?? (mp3 ? const Object() : null);
    final singing = _flow.song != null;
    // In the small window only the background, the words and the countdown: nothing else to fit in a stamp.
    final small = _small;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_flow.video?.view case final video? when !mp3)
          // (Taps are for the stage: the buttons come back.)
          ColoredBox(key: const Key('party-video'), color: Colors.black, child: IgnorePointer(child: video))
        else
          StageBackdropView(backdrop: backdrop),
        if (_flow.video != null && _flow.video!.view == null && !mp3)
          Center(child: Padding(padding: const EdgeInsets.all(48), child: PartyStroked('${_flow.song?.title ?? ''}\non ${_tv.engine?.tv ?? 'the TV'}', size: 26))),
        // A tap brings the buttons back while a song is on.
        Positioned.fill(
          child: GestureDetector(
            key: const Key('party-stage-tap'),
            behavior: HitTestBehavior.translucent,
            onTap: _poke,
          ),
        ),
        if (!singing && !small)
          ValueListenableBuilder<IdlePage?>(
            valueListenable: _suggest,
            builder: (context, page, _) => IgnorePointer(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, if (now != null) now]),
                child: page == null ? Center(key: const ValueKey('select'), child: _selectScreen(context, size)) : KeyedSubtree(key: ValueKey(page), child: IdlePageView(page: page)),
              ),
            ),
          ),
        // A queue brought back from the last party: it starts when the host says (above the select screen, which takes no touch).
        if (!singing && !small && _flow.held && !_res.isEmpty)
          ValueListenableBuilder<String>(
            valueListenable: _shown,
            builder: (_, typed, __) => typed.isNotEmpty ? const SizedBox.shrink() : Align(alignment: const Alignment(0, 0.6), child: _startQueue((size.shortestSide * 0.2).clamp(48.0, 120.0))),
          ),
        if (singing && _flow.result == null) ...[
          // The words come when the music does, and not while the song's name is in the middle.
          if (s != null && !_flow.loading && _flow.lines.isNotEmpty)
            ValueListenableBuilder<int>(
              valueListenable: _flow.position,
              builder: (_, ms, words) => ms < _introMs ? const SizedBox.shrink() : words!,
              child: Align(
              alignment: Alignment.bottomCenter,
              child: StageTwoLines(
                lines: _flow.lines,
                position: _flow.position,
                dim: backdrop.dim,
                effect: backdrop.effect,
                hold: Duration(milliseconds: backdrop.holdMs),
                fontScale: 1.0,
                breakMs: _flow.wordsBreakMs,
                dots: _flow.wordDots,
              ),
              ),
            ),
          if (s != null && !small && !_flow.loading && _flow.lines.isEmpty && !mp3)
            Center(
              child: PartyStroked(partyText('no_words'), size: 26),
            ),
          if (_flow.loading && !small)
            const Center(child: CircularProgressIndicator(color: partyPink)),
          // The name and the artist of the song, in the middle, as it starts.
          if (s != null && !small && !_flow.loading && _introMs > 0 && _flow.song != null) _intro(_flow.song!),
          if (!small) _announcement(),
          _countdown(),
          if (!small) ...[
            _musicRing(),
            _pauseCard(),
            _getReady(),
          ],
        ],
        if (small)
          const SizedBox.shrink()
        else if (_flow.result != null)
          Positioned.fill(
            child: Builder(builder: (context) {
              final card = PartyScoreCard(result: _flow.result!, onTap: _flow.next, countFor: Duration(milliseconds: _flow.scoreCountMs), style: _rules.scoreStyle, confetti: _rules.confetti, confettiFor: Duration(milliseconds: _rules.confettiMs), confettiAlways: _rules.confettiAlways);
              // The collage beside the score.
              return _collage == null ? card : Row(children: [Expanded(child: card), Expanded(child: _collageView())]);
            }),
          )
        else if (_collage != null)
          Positioned.fill(child: GestureDetector(onTap: _clearCollage, child: _collageView())),
        if (!small)
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Align(
              alignment: Alignment.topCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _topBar(context, singing),
                  if (_toast != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: PartyMarquee(
                        key: const Key('party-toast'),
                        parts: [
                          StrokedPart(_toast!, size: 18, color: Colors.white),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // The pink tab at the right edge opens the keypad.
        if (_side != _Side.keypad && _chrome && !_small)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: Material(
                color: partyPink,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(16),
                ),
                child: InkWell(
                  key: const Key('party-keypad-tab'),
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(16),
                  ),
                  onTap: () => setState(() {
                    _side = _Side.keypad;
                    _left = false;
                  }),
                  child: const SizedBox(
                    width: 44,
                    height: 78,
                    child: Icon(
                      Icons.dialpad_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _round({
    required Key k,
    required IconData icon,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    String? tooltip,
  }) => Material(
    color: const Color(0xE6202228),
    shape: const CircleBorder(),
    child: InkWell(
      key: k,
      customBorder: const CircleBorder(),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Tooltip(
        message: tooltip ?? '',
        excludeFromSemantics: tooltip == null,
        // A tooltip comes on a long press: not where that does something.
        triggerMode: onLongPress == null ? null : TooltipTriggerMode.manual,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    ),
  );

  Widget _topBar(BuildContext context, bool singing) {
    final showButtons = _chrome && !_small;
    final song = _flow.song;
    // Everything on the buttons' middle line (the R and its number, the song's line and the melody note were hanging from the
    // top of the row, higher than the round buttons' icons).
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showButtons)
          _round(
            k: const Key('party-host-button'),
            icon: Icons.tune_rounded,
            tooltip: 'Host panel',
            onTap: () => setState(() {
              _left = !_left;
              if (_left) _side = _Side.none;
            }),
          ),
        if (showButtons && !_left) ...[
          const SizedBox(width: 8),
          _round(
            k: const Key('party-lock'),
            icon: Icons.lock_outline_rounded,
            tooltip: 'Party lock',
            // With no TV the phone plays the videos itself: they go on being drawn.
            onTap: () => unawaited(PartyLock.show(context, blackout: _tv.engine != null)),
          ),
          // The stage, smaller, in a window over the other apps (with no TV: on one it is there already).
          if (_tv.engine == null)
            PipButton(
              round: (tap) => Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _round(k: const Key('party-pip'), icon: Icons.picture_in_picture_alt_rounded, tooltip: 'Small window', onTap: tap),
              ),
            ),
        ],
        if (singing && song != null) ...[
          const SizedBox(width: 8),
          ..._reserved(),
          Expanded(
            // Typing a number while a song plays shows that number and the song it stands for here; otherwise what is playing.
            child: Align(
              alignment: Alignment.centerLeft,
              child: ValueListenableBuilder<String>(
                valueListenable: _shown,
                builder: (_, typed, __) => typed.isNotEmpty
                    ? _selecting(typed)
                    : ListenableBuilder(
                        listenable: Listenable.merge([_info, _res]),
                        builder: (_, __) =>
                            _infoLine(song, _info.value) ??
                            const SizedBox(height: 26),
                      ),
              ),
            ),
          ),
          // The guide melody is on (top right, while a song plays).
          Padding(padding: const EdgeInsets.only(left: 10), child: MelodyNote(on: (_flow.melody ?? 0) > 0)),
        ] else
          const Spacer(),
        const SizedBox(width: 8),
        if (showButtons) ...[
          // Another background video at once; held, all of them to choose from.
          // (With a panel open there is no room for it: the keypad has its own.)
          if (!_left && _side == _Side.none) ...[
            _round(k: const Key('party-bgv'), icon: Icons.wallpaper_rounded, onTap: _nextBgv, onLongPress: _pickBgv),
            const SizedBox(width: 8),
            // With the camera behind the words: front to back and back again.
            if (backdrop.kind == BackdropKind.camera) ...[
              _round(k: const Key('party-camera-flip'), icon: Icons.flip_camera_android_rounded, onTap: _flipCamera),
              const SizedBox(width: 8),
            ],
          ],
          _invitePill(),
        ],
      ],
    );
  }

  static const _yellow = Color(0xFFFFC107);

  /// How long the title card stays in the middle of the screen as the song starts (see [PartyFlow.introMs]).
  int get _introMs => _flow.introMs;

  /// "Next up": who sings what, before the song starts.
  Widget _announcement() => IgnorePointer(
        child: ValueListenableBuilder<({String singer, String title, String artist})?>(
          valueListenable: _flow.announcing,
          builder: (_, a, __) => a == null
              ? const SizedBox.shrink()
              : Center(
                  child: Column(
                    key: const Key('party-announce'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PartyStroked(partyText('next_up'), size: 28, color: _yellow),
                      const SizedBox(height: 6),
                      PartyStroked(a.singer, size: 72, color: partyPink),
                      PartyStroked(a.title, size: 44, maxLines: 2),
                      if (a.artist.isNotEmpty) PartyStroked(a.artist, size: 28, color: _yellow),
                    ],
                  ),
                ),
        ),
      );

  /// The next singer's own phone is told to get ready too.
  void _callGuest() => widget.server.readyCall = _flow.getReady.value?.singer;

  /// Near the end of a song: the next singer is called, at the top (clear of the words and the buttons' corner).
  Widget _getReady() => IgnorePointer(
        child: ValueListenableBuilder<({String singer, String title})?>(
          valueListenable: _flow.getReady,
          builder: (_, call, __) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            child: call == null ? const SizedBox.shrink() : Align(alignment: const Alignment(0, -0.78), child: GetReadyBanner(key: const Key('party-get-ready'), singer: call.singer, title: call.title)),
          ),
        ),
      );

  /// In a long break in the singing: the song, the singer and who is next, above the words.
  Widget _pauseCard() => IgnorePointer(
        child: ValueListenableBuilder<PartyPause?>(
          valueListenable: _flow.pause,
          builder: (_, p, __) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: p == null ? const SizedBox.shrink() : Align(alignment: const Alignment(0, -0.35), child: PartyPauseCard(key: const Key('party-pause'), pause: p)),
          ),
        ),
      );

  /// The instrumental timer, in the corner below the buttons.
  Widget _musicRing() => IgnorePointer(
    child: ValueListenableBuilder<({int left, int of})?>(
      valueListenable: _flow.instrumental,
      builder: (_, ring, __) => Align(
        alignment: const Alignment(0.95, -0.55),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: ring == null ? const SizedBox.shrink() : InstrumentalRing(key: const Key('party-music-ring'), left: ring.left, of: ring.of, style: _rules.ringStyle),
        ),
      ),
    ),
  );

  Widget _countdown() => IgnorePointer(
    child: ValueListenableBuilder<int>(
      valueListenable: _flow.count,
      builder: (_, n, __) => n == 0
          ? const SizedBox.shrink()
          : Align(
              // Above the words.
              alignment: const Alignment(0, -0.35),
              child: PartyStroked(
                '$n',
                size: 140,
                color: _yellow,
                key: const Key('party-countdown'),
              ),
            ),
    ),
  );

  /// Where an MP3 plays from, as the guests' page marks it (null: not an MP3).
  IconData? _mp3Mark(String path) => !isPartyMp3(path)
      ? null
      : switch (widget.server.mp3?.sourceOf(path)) {
          Mp3Source.tv => Icons.tv_rounded,
          Mp3Source.library => Icons.library_music_rounded,
          _ => Icons.smartphone_rounded,
        };

  Widget _intro(PartySong song) => IgnorePointer(
    child: ValueListenableBuilder<int>(
      valueListenable: _flow.position,
      builder: (_, ms, __) => AnimatedOpacity(
        key: const Key('party-intro'),
        duration: const Duration(milliseconds: 700),
        opacity: ms < _introMs ? 1 : 0,
        child: Align(
          alignment: const Alignment(0, -0.3),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: switch (_flow.titleCard) {
              final c? => SongTitleCard(number: c.number, title: c.title, artist: c.artist, singer: c.singer, mark: _mp3Mark(song.path)),
              null => SongTitleCard(title: song.title, artist: song.artist),
            },
          ),
        ),
      ),
    ),
  );

  // ---- the line at the top: now playing and what is reserved, taking turns ----

  /// Seconds the song has been going, less the time its name is in the middle (the line starts when that is over).
  /// 3, 2, 1 before a song (0: not counting).
  final _info = ValueNotifier<int>(-1);
  Timer? _infoTimer;

  /// Each item shows this long, then the line is empty this long before the next.
  static const _infoShow = 5;
  static const _infoGap = 4;

  void _startInfo() {
    _infoTimer?.cancel();
    // (With the name staying in the middle the line starts at once, with what comes next.)
    _info.value = _flow.nameStays ? 0 : -(_introMs ~/ 1000);
    _infoTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _info.value++,
    );
  }

  /// What the line says now: "Now playing", then the reserved songs one by one (null: nothing for the moment).
  Widget? _infoLine(PartySong song, int tick) {
    if (tick < 0 || tick % (_infoShow + _infoGap) >= _infoShow) return null;
    final reserved = _res.items;
    // An MP3 whose name stays in the middle: no "Now playing" (it would say it twice), only what comes next.
    final stays = _flow.nameStays;
    if (stays && reserved.isEmpty) return null;
    final at = stays ? 1 + (tick ~/ (_infoShow + _infoGap)) % reserved.length : (tick ~/ (_infoShow + _infoGap)) % (1 + reserved.length);
    if (at == 0) return _nowPlaying(song);
    final next = _byPath[reserved[at - 1]];
    final by = _res.whoOf(reserved[at - 1], _rules.hostName);
    return PartyMarquee(
      key: const Key('party-reserved-line'),
      parts: [
        StrokedPart(
          '${partyText(at == 1 ? 'coming_next' : 'coming_then')}  ',
          size: 15,
          weight: FontWeight.w600,
        ),
        if ((next?.number ?? customNumberOf(reserved[at - 1])) case final n? when n > 0) ...[
          StrokedPart(_num(n), size: 22, color: partyPink),
          const StrokedPart('  –  ', size: 22),
        ],
        // (A file reserved from a folder: its name, never its path.)
        StrokedPart(next?.title ?? songNameOf(reserved[at - 1]), size: 22),
        if (next != null && next.artist.isNotEmpty) ...[
          const StrokedPart('  –  ', size: 22),
          StrokedPart(next.artist, size: 20, color: _yellow),
        ],
        StrokedPart('   ($by)', size: 15, weight: FontWeight.w600),
      ],
    );
  }

  /// "Now playing: title – artist" (a long one scrolls along; its size does not change).
  Widget _nowPlaying(PartySong song) => PartyMarquee(
    key: const Key('party-now-title'),
    parts: [
      StrokedPart('${partyText('now_playing')}  ', size: 15, weight: FontWeight.w600),
      // (An MP3 has no number: not "YouTube", which number 0 is for a video.)
      if (!isPartyMp3(song.path)) ...[
        StrokedPart(_num(song.number), size: 22, color: partyPink),
        const StrokedPart('  –  ', size: 22),
      ],
      StrokedPart(song.title, size: 22),
      if (song.artist.isNotEmpty) ...[
        const StrokedPart('  –  ', size: 22),
        StrokedPart(song.artist, size: 20, color: _yellow),
      ],
    ],
  );

  /// The number being typed while a song plays: boxed in pink with the song's name and artist when there is such a song,
  /// plain yellow digits when there is not.
  Widget _selecting(String typed) {
    final found = _songTyped(typed);
    final digits = typed.padLeft(6, '0');
    if (found == null) {
      return PartyStroked(
        digits,
        size: 26,
        color: _yellow,
        key: const Key('party-sel-number'),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: partyPink, width: 3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: PartyStroked(
            digits,
            size: 24,
            color: partyPink,
            key: const Key('party-sel-number'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: PartyMarquee(
            key: const Key('party-sel-title'),
            parts: [
              StrokedPart(found.title, size: 22),
              if (found.artist.isNotEmpty) ...[
                const StrokedPart('  ', size: 22),
                StrokedPart(found.artist, size: 20, color: _yellow),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// "R 2": the songs reserved.
  /// How many songs are reserved, at the start of the top line: as the setting says ([PartyRules.reservedLook]).
  List<Widget> _reserved() => switch (_rules.reservedLook) {
        ReservedLook.box => [_reservedBadge(), const SizedBox(width: 12)],
        ReservedLook.outline => [ReservedMark(count: _res.length, padding: const EdgeInsets.only(left: 4, right: 14))],
      };

  Widget _reservedBadge() => Container(
    key: const Key('party-reserved-badge'),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: const Color(0xFF1E6FD9),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.white70, width: 1.5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Text(
            'R',
            style: TextStyle(
              color: Color(0xFF1E6FD9),
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '${_res.length}',
            key: const Key('party-reserved-count'),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _invitePill() => ValueListenableBuilder<int>(
    valueListenable: widget.server.guestCount,
    builder: (_, n, __) => Material(
      color: const Color(0xE6202228),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        key: const Key('party-invite'),
        borderRadius: BorderRadius.circular(24),
        onTap: () => setState(
          () => _side = _side == _Side.join ? _Side.none : _Side.join,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.qr_code_2_rounded,
                color: Colors.white,
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                partyText('invite', {'count': n}),
                key: const Key('party-invite-count'),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// "Select a Song" and the number typed (with the song's name and artist under it once it is a real song).
  /// The queue brought back from the last party waits for this.
  Widget _startQueue(double big) => FilledButton.icon(
        key: const Key('party-start-queue'),
        style: FilledButton.styleFrom(backgroundColor: partyPink, foregroundColor: Colors.white, padding: EdgeInsets.symmetric(horizontal: big * 0.3, vertical: big * 0.12)),
        onPressed: () {
          _flow.release();
          setState(() {});
        },
        icon: Icon(Icons.play_arrow_rounded, size: big * 0.3),
        label: Text(partyText('start_queue', {'count': _res.length}), style: TextStyle(fontSize: big * 0.2, fontWeight: FontWeight.w800)),
      );

  Widget _selectScreen(BuildContext context, Size size) {
    final big = (size.shortestSide * 0.2).clamp(48.0, 120.0);
    return ValueListenableBuilder<String>(
      valueListenable: _shown,
      builder: (_, digits, __) {
        final song = _songTyped(digits);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(
              // (A guest typing on their phone: their name, so the room knows whose number it is.)
              digits.isNotEmpty && _shownBy != null ? partyText('choosing', {'name': _shownBy}) : partyText('select_song'),
              size: big * 0.5,
              key: const Key('party-select'),
            ),
            const SizedBox(height: 6),
            // Never wider than the stage (it is narrower while a panel is open).
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                key: const Key('party-digits'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final c in digits.padLeft(6, '0').split(''))
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: big * 0.04),
                      child: PartyStroked(c, size: big, color: partyPink),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: big * 0.9,
              child: digits.isEmpty
                  ? null
                  : song == null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: PartyStroked(
                        partyText('no_song_number', {'number': digits}),
                        size: big * 0.3,
                        color: const Color(0xFFFF8A80),
                        key: const Key('party-none'),
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PartyStroked(
                          song.title,
                          size: big * 0.34,
                          key: const Key('party-typed-title'),
                        ),
                        if (song.artist.isNotEmpty)
                          PartyStroked(
                            song.artist,
                            size: big * 0.3,
                            color: const Color(0xFFFFC107),
                            key: const Key('party-typed-artist'),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// A song's title card as it starts, the way a karaoke machine shows it over the intro: the song's number, its name, the
/// artist, and (at a party) who sings it. [scale] makes it larger (the TV).
class SongTitleCard extends StatelessWidget {
  const SongTitleCard({super.key, required this.title, this.number = '', this.artist = '', this.singer = '', this.scale = 1, this.mark});

  /// Above the name: where an MP3 plays from (the TV, the phone, the Library; null: a karaoke song).
  final IconData? mark;

  final String number;
  final String title;
  final String artist;
  final String singer;
  final double scale;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (mark case final m?) ...[
            StrokedIcon(m, size: 34 * scale, key: const Key('party-intro-mark')),
            SizedBox(height: 4 * scale),
          ],
          if (number.isNotEmpty) ...[
            PartyStroked(number, size: 30 * scale, color: partyPink, key: const Key('party-intro-number')),
            SizedBox(height: 4 * scale),
          ],
          PartyStroked(title, size: 44 * scale, maxLines: 2, key: const Key('party-intro-title')),
          if (artist.isNotEmpty) ...[
            SizedBox(height: 8 * scale),
            PartyStroked(artist, size: 28 * scale, color: const Color(0xFFFFC107), maxLines: 2, key: const Key('party-intro-artist')),
          ],
          if (singer.isNotEmpty) ...[
            SizedBox(height: 16 * scale),
            PartyStroked(partyText('intro_sung_by', {'singer': singer}), size: 26 * scale, maxLines: 2, key: const Key('party-intro-singer')),
          ],
        ],
      );
}

/// Words with a black outline, readable on any picture.
class PartyStroked extends StatelessWidget {
  const PartyStroked(
    this.text, {
    super.key,
    required this.size,
    this.color = Colors.white,
    this.weight = FontWeight.w900,
    this.maxLines = 1,
  });

  final String text;
  final double size;
  final Color color;
  final FontWeight weight;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontSize: size, fontWeight: weight, height: 1.1);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size * 0.14).clamp(3.0, 9.0)
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black;
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: base.copyWith(foreground: stroke),
        ),
        Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: base.copyWith(color: color),
        ),
      ],
    );
  }
}

/// A piece of the words in a line: its own colour and size.
/// How many songs are reserved, at the start of the stage's top line: an outlined pink R and the number, in the line's own
/// letters (the phone's stage and the TV). Nothing while no song waits; it comes and goes with a short fade.
class ReservedMark extends StatelessWidget {
  const ReservedMark({super.key, required this.count, this.size = 20, this.padding = EdgeInsets.zero});

  final int count;
  final double size;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: count == 0
            ? const SizedBox.shrink()
            : Padding(
                key: const Key('party-reserved-mark'),
                padding: padding,
                child: Semantics(
                  label: '$count reserved',
                  child: ExcludeSemantics(
                    child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      PartyStroked('R', size: size, color: partyPink),
                      SizedBox(width: size / 4),
                      PartyStroked('$count', key: const Key('party-reserved-count'), size: size, weight: FontWeight.w800),
                    ]),
                  ),
                ),
              ),
      );
}

/// The guide melody is on: a note at the end of the stage's top line, drawn as its words are (white, outlined in black), a
/// little faded so it stays out of the way. It comes and goes with a short fade; nothing shows while the melody is off.
class MelodyNote extends StatelessWidget {
  const MelodyNote({super.key, required this.on, this.size = 20});

  final bool on;

  /// The note's height: the phone's top line, bigger on a TV.
  final double size;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: on
            ? Opacity(
                key: const Key('melody-on-badge'),
                opacity: 0.75,
                child: Semantics(label: 'Melody on', child: StrokedIcon(Icons.music_note_rounded, size: size)),
              )
            : SizedBox(width: size, height: size),
      );
}

/// An icon drawn like [PartyStroked]'s words: white (or [color]) with a black edge, so it reads on any video.
class StrokedIcon extends StatelessWidget {
  const StrokedIcon(this.icon, {super.key, required this.size, this.color = Colors.white});

  final IconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final glyph = String.fromCharCode(icon.codePoint);
    final base = TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, height: 1);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size * 0.14).clamp(2.5, 7.0)
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black;
    return ExcludeSemantics(
      child: Stack(alignment: Alignment.center, children: [
        Text(glyph, style: base.copyWith(foreground: edge)),
        Text(glyph, style: base.copyWith(color: color)),
      ]),
    );
  }
}

class StrokedPart {
  const StrokedPart(
    this.text, {
    required this.size,
    this.color = Colors.white,
    this.weight = FontWeight.w900,
  });

  final String text;
  final double size;
  final Color color;
  final FontWeight weight;
}

/// One line of outlined words that keeps its size: when it is longer than its room it scrolls along (waiting a moment at
/// each end), when it fits it stands still.
class PartyMarquee extends StatefulWidget {
  const PartyMarquee({super.key, required this.parts});

  final List<StrokedPart> parts;

  @override
  State<PartyMarquee> createState() => _PartyMarqueeState();
}

class _PartyMarqueeState extends State<PartyMarquee>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);

  /// How fast a long line moves, in pixels a second.
  static const _speed = 45.0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  TextSpan _spans({required bool outline}) {
    return TextSpan(
      children: [
        for (final p in widget.parts)
          TextSpan(
            text: p.text,
            style: TextStyle(
              fontSize: p.size,
              fontWeight: p.weight,
              height: 1.1,
              foreground: outline
                  ? (Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = (p.size * 0.14).clamp(3.0, 9.0)
                      ..strokeJoin = StrokeJoin.round
                      ..color = Colors.black)
                  : null,
              color: outline ? null : p.color,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: _spans(outline: false),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final width = painter.width + 6;
        final height = painter.height;
        painter.dispose();
        final room = box.maxWidth;
        Widget line() => Stack(
          children: [
            Text.rich(
              _spans(outline: true),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
            ),
            Text.rich(
              _spans(outline: false),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
            ),
          ],
        );
        if (!room.isFinite || width <= room) {
          if (_controller.isAnimating) _controller.stop();
          return SizedBox(height: height, child: line());
        }
        final distance = width - room;
        // Along, a rest, back, a rest: and again.
        final move = (distance / _speed * 1000).round();
        const rest = 1500;
        final run = Duration(milliseconds: 2 * move + 2 * rest);
        if (_controller.duration != run || !_controller.isAnimating) {
          _controller.duration = run;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _controller.repeat();
          });
        }
        final a = rest / run.inMilliseconds;
        final m = move / run.inMilliseconds;
        double along(double c) {
          if (c < a) return 0;
          if (c < a + m) return (c - a) / m;
          if (c < 2 * a + m) return 1;
          return 1 - (c - 2 * a - m) / m;
        }

        return ClipRect(
          child: SizedBox(
            height: height,
            width: room,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: width,
              maxWidth: width,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (_, child) => Transform.translate(
                  offset: Offset(-distance * along(_controller.value), 0),
                  child: child,
                ),
                child: line(),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A long break in the singing: the song's name, who sings it and who is next ([scale]: larger on a TV).
class PartyPauseCard extends StatelessWidget {
  const PartyPauseCard({super.key, required this.pause, this.scale = 1});

  final PartyPause pause;
  final double scale;

  static const _yellow = Color(0xFFFFC107);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 16 * scale),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(pause.title, size: 40 * scale, maxLines: 2),
            if (pause.artist.isNotEmpty) PartyStroked(pause.artist, size: 26 * scale, color: _yellow),
            if (pause.singer.isNotEmpty) ...[
              SizedBox(height: 6 * scale),
              PartyStroked(partyText('pause_singing', {'singer': pause.singer}), size: 26 * scale, color: partyPink),
            ],
            if (pause.next != null) ...[
              SizedBox(height: 10 * scale),
              PartyStroked(partyText('pause_next', {'next': pause.next}), key: const Key('party-pause-next'), size: 20 * scale, weight: FontWeight.w700),
            ],
          ],
        ),
      );
}

/// "Get ready": the next singer is called near the end of a song ([scale]: larger on a TV).
class GetReadyBanner extends StatelessWidget {
  const GetReadyBanner({super.key, required this.singer, required this.title, this.scale = 1});

  final String singer, title;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 18 * scale, vertical: 8 * scale),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(18 * scale)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(partyText('get_ready'), size: 18 * scale, color: const Color(0xFFFFC107)),
            PartyStroked(singer, size: 34 * scale, color: partyPink),
            PartyStroked(title, size: 20 * scale, weight: FontWeight.w700),
          ],
        ),
      );
}
