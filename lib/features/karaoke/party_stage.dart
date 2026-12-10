/// The karaoke party screen, laid out like a karaoke box: the stage picture fills the screen; "Select a Song" and the number
/// typed show in the middle; the host panel slides in from the left, the song keypad (or the invitation with its QR code)
/// from the right. Songs are reserved from the keypad, the host panel or the guests' phones, and play one after the other.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/screen_awake.dart';
import '../tv/tv_karaoke_engine.dart';
import 'lyric_font.dart';
import 'karaoke_engine.dart';
import 'karaoke_playlists.dart';
import 'karaoke_keypad.dart' show ReservationsSheet;
import 'karaoke_reservations.dart';
import 'lyric_stage.dart';
import 'party_flow.dart';
import 'party_invite.dart';
import 'party_panels.dart';
import 'party_rules.dart';
import 'party_server.dart';
import 'party_suggest.dart';
import 'party_tv.dart';
import 'score_card.dart';
import 'song_reports.dart';
import 'voice_numbers.dart';
import 'soundfont_store.dart';
import 'stage_backdrop.dart';

enum _Side { none, keypad, join }

class PartyStageScreen extends StatefulWidget {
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
    this.speakDigit,
    this.playScore,
    this.endGrace = const Duration(seconds: 4),
    this.onSounds,
    this.connectTv,
    this.linkedTv,
    this.playlists,
    this.speak,
    this.playCheer,
    this.announceFor = const Duration(seconds: 3),
    this.cheerAfter = const Duration(milliseconds: 2400),
    this.afterScore = const Duration(seconds: 9),
  });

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

  /// Opens the choice of sounds, from the settings (null: not offered).
  final VoidCallback? onSounds;

  /// The saved playlists, to drop into the queue as a set list (null: not offered).
  final KaraokePlaylists? playlists;

  /// Says the announcement aloud (the phone's voice; a test passes its own) and plays the cheer after a good score.
  final Future<void> Function(String text)? speak;
  final Future<void> Function()? playCheer;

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

  /// How long after the last words the song is ended (when the setting is on).
  final Duration endGrace;

  /// How long the score stays up before the next song starts.
  final Duration afterScore;

  @override
  State<PartyStageScreen> createState() => _PartyStageScreenState();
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
  final _awake = Completer<void>();

  /// The songs, one after the other; the TV they are sung on.
  late final PartyFlow _flow = PartyFlow(
    phone: widget.engine,
    tv: () => _tv.engine,
    store: widget.store,
    reservations: _res,
    rules: _rules,
    byPath: _byPath,
    say: _say,
    onMoment: _moment,
    announceFor: widget.announceFor,
    cheerAfter: widget.cheerAfter,
    afterScore: widget.afterScore,
    endGrace: widget.endGrace,
    onNow: widget.onNow,
    speak: widget.speak,
    playScore: widget.playScore,
    playCheer: widget.playCheer,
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

  // The idle list: seconds the select screen has been left alone and the songs shown (null: none).
  int _idle = 0;
  Timer? _idleTimer;
  final ValueNotifier<({List<PartySong> songs, bool recent})?> _suggest = ValueNotifier(null);

  /// Something the stage shows has changed.
  void _redraw() {
    if (!mounted) return;
    setState(() {});
    _mirror();
  }

  /// What the screen does at each step of a song.
  void _moment(PartyMoment moment) {
    if (moment == PartyMoment.ended) return _infoTimer?.cancel();
    if (!mounted) return;
    switch (moment) {
      case PartyMoment.opening:
        _touched();
        _chrome = true;
        _armHide();
      case PartyMoment.opened:
        _startInfo();
        if (_rules.bgvRotate && (_rules.bgvEvery == 0 || _bgvDue)) _rotateBgv();
        _bgvDue = false;
      case PartyMoment.singing:
        _armHide();
      case PartyMoment.score:
        _chrome = true;
        _armHide();
      case PartyMoment.ended:
    }
  }

  /// The TV is told what the stage shows.
  void _mirror() {
    if (!mounted || _tv.engine == null) return;
    String line(String path) {
      final s = _byPath[path];
      final by = _res.singerOf(path);
      return '${s == null ? path.split(RegExp(r'[\\/]')).last : '${padNumber(s.number)}  –  ${s.title}'}${by == null ? '' : '  ($by)'}';
    }

    _tv.show(
      partyOnTv(_flow, typed: _digits.value, found: _typed, list: _suggest.value),
      // The video behind the words here plays behind them there too (a picture of this phone's does not go: the TV has its own).
      video: backdrop.kind == BackdropKind.video ? backdrop.path : null,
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
    }
  }

  KaraokeReservations get _res => widget.reservations;
  PartyRules get _rules => widget.rules;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    unawaited(ScreenAwake.during(() => _awake.future));
    _rules.addListener(_changed);
    _res.addListener(_changed);
    unawaited(_rules.load().then((_) => _armHide()));
    unawaited(_startBgv());
    _syncRotation();
    _armHide();
    _digits.addListener(_touched);
    _flow.addListener(_redraw);
    for (final shown in [_digits, _flow.announcing, _flow.count, _suggest]) {
      shown.addListener(_mirror);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tv = mounted ? widget.linkedTv?.call() : null;
      if (tv != null) _tv.use(tv);
    });
    unawaited(LyricFont.ensureLoaded());
    widget.server.hostControl = PartyHostControl(
      togglePlay: () async {
        final s = _flow.session;
        if (s != null && !s.loading && _flow.result == null) await s.togglePlay();
      },
      stop: _flow.stop,
      playing: () => _flow.session?.playing ?? false,
    );
    _idleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _idleTick();
      _mirror();
    });
  }

  /// Something was typed: the idle list goes and the wait starts again.
  void _touched() {
    _idle = 0;
    if (_suggest.value != null) _suggest.value = null;
  }

  void _idleTick() {
    final waiting = _flow.idle && _digits.value.isEmpty;
    if (!waiting || _rules.suggestAfter == 0) {
      _touched();
      return;
    }
    if (_suggest.value != null) return;
    if (++_idle < _rules.suggestAfter) return;
    final recent = _rules.suggestRecent ? [for (final p in _flow.recent) if (_byPath[p] != null) _byPath[p]!] : <PartySong>[];
    final rows = ((MediaQuery.sizeOf(context).height - 330) / 42).floor().clamp(3, 8);
    if (recent.isNotEmpty) {
      _suggest.value = (songs: recent.take(rows).toList(), recent: true);
      return;
    }
    if (widget.songs.isEmpty) return;
    final all = [...widget.songs]..shuffle(Random());
    _suggest.value = (songs: all.take(rows).toList(), recent: false);
  }

  @override
  void dispose() {
    _rules.removeListener(_changed);
    _res.removeListener(_changed);
    widget.server.hostControl = null;
    _idleTimer?.cancel();
    _suggest.dispose();
    _digits.removeListener(_touched);
    _chromeTimer?.cancel();
    _toastTimer?.cancel();
    _infoTimer?.cancel();
    _info.dispose();
    _rotateTimer?.cancel();
    unawaited(_voice?.dispose());
    _flow.dispose();
    _tv.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    _digits.dispose();
    if (!_awake.isCompleted) _awake.complete();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _syncRotation();
    _flow.autoStart();
    _mirror();
  }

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
          if (_flow.song == null) {
            _rotateBgv();
          } else {
            _bgvDue = true;
          }
        },
      );
    }
  }

  static const _lastBgvKey = 'party_bgv_last';

  /// The stage opens on a video other than the one it showed last time (with the rotation on), not always on the same first one.
  Future<void> _startBgv() async {
    await backdropLoaded;
    await _rules.load();
    if (!mounted || !_rules.bgvRotate) return;
    String? last;
    try {
      last = (await SharedPreferences.getInstance()).getString(_lastBgvKey);
    } catch (_) {}
    _rotateBgv(also: last);
  }

  /// Puts another video of the BGV folder behind the words (not the same as now; the choice kept for the stage is not changed).
  void _rotateBgv({String? also}) {
    if (!mounted) return;
    final all = widget.bgvList();
    if (all.isEmpty) return;
    final others = all.where((p) => p != backdrop.path && p != also).toList();
    if (others.isEmpty) return;
    final next = others[_random.nextInt(others.length)];
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_lastBgvKey, next)).catchError((_) => false));
    setState(
      () => backdrop = backdrop.copyWith(kind: BackdropKind.video, path: next),
    );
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

  PartySong? get _typed =>
      _digits.value.isEmpty ? null : _byNumber[int.parse(_digits.value)];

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
    // The number is said only while there is no song playing or queued (it would talk over the song).
    if (_rules.speakNumbers && _quiet) {
      final say = widget.speakDigit ?? (_voice ??= VoiceNumbers()).speak;
      say(d);
    }
  }

  void _delete() {
    if (_digits.value.isNotEmpty) {
      _digits.value = _digits.value.substring(0, _digits.value.length - 1);
    }
  }

  void _reserveTyped({required bool first}) {
    if (_digits.value.isEmpty) return _say('Type a song number first.');
    final song = _typed;
    if (song == null) return _say('There is no song ${_digits.value}.');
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
      _say('Playing ${song.title}.');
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
    final s = _flow.session;
    if (s != null && !s.loading && !s.done && _flow.result == null) {
      return s.togglePlay();
    }
    final song = _typed;
    if (song != null) {
      _digits.value = '';
      return _flow.start(song.path);
    }
    if (_digits.value.isNotEmpty) {
      return _say('There is no song ${_digits.value}.');
    }
    // A second tap while a song is being got ready does not take the next one too.
    if (_flow.starting) return;
    final next = _res.next;
    if (next == null) {
      return _say('Type a song number, or reserve songs first.');
    }
    await _flow.start(next);
  }

  Future<void> _list() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ReservationsSheet(reservations: _res, onPlay: _flow.start),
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
        waiting: _res.items,
        labelOf: (p) => _byPath[p]?.title ?? p.split(RegExp(r'[\\/]')).last,
        onAdd: (paths) {
          var added = 0;
          for (final p in paths) {
            if (_res.reserve(p, by: _rules.hostName) > 0) added++;
          }
          if (added > 0) _rules.addSinger(_rules.hostName);
          _say(added == 0 ? 'Those songs are waiting already.' : '$added song${added == 1 ? '' : 's'} added to the queue.');
        },
      );

  /// The host says the song being sung is wrong: it goes to the list of reported songs.
  void _report(String reason) {
    final song = _flow.song;
    if (song == null) return;
    unawaited(SongReports.instance.add(by: _rules.hostName, number: song.number, title: song.title, artist: song.artist, reason: reason));
    _say('Thanks, "${song.title}" is on the list to fix.');
  }

  Future<void> _end() async {
    final yes = await showDialog<bool>(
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
    // The night's scores are shown before everything is forgotten.
    if (mounted && _rules.leaderboard().isNotEmpty) await showLeaderboard(context, _rules, title: "TONIGHT'S SCORES");
    _rules.reset();
    if (mounted) Navigator.of(context).pop();
  }

  void _back() {
    if (_left) return setState(() => _left = false);
    if (_side != _Side.none) return setState(() => _side = _Side.none);
    unawaited(_end());
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final leftWidth = (size.width * 0.4).clamp(320.0, 460.0);
    final rightWidth = (size.width * 0.28).clamp(260.0, 360.0);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Row(
          children: [
            if (_left)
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
                  onSounds: widget.onSounds,
                  onReport: _report,
                  onTv: widget.connectTv == null ? null : _toTv,
                  onLists: widget.playlists == null ? null : _lists,
                  onRemote: _remote,
                  tvName: _tv.engine?.tv,
                ),
              ),
            Expanded(child: _stage(context)),
            if (_side == _Side.keypad)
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
            if (_side == _Side.join)
              SizedBox(
                width: rightWidth,
                child: PartyJoinPanel(
                  key: const Key('party-join-panel'),
                  server: widget.server,
                  hostName: _rules.hostName,
                  port: widget.port,
                ),
              ),
          ],
        ),
      ),
    );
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
      onDigit: _press,
      onDelete: _delete,
      onClear: () => _digits.value = '',
      onReserve: () => _reserveTyped(first: false),
      onFirst: _rules.allowFirst ? () => _reserveTyped(first: true) : null,
      onList: _list,
      onBackground: _background,
      onPlay: _playButton,
      onStop: _flow.stop,
      playing: s != null && s.playing && _flow.result == null,
      listCount: _res.length,
    );
  }

  Widget _stage(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final s = _flow.session;
    final singing = _flow.song != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        StageBackdropView(backdrop: backdrop),
        // A tap brings the buttons back while a song is on.
        Positioned.fill(
          child: GestureDetector(
            key: const Key('party-stage-tap'),
            behavior: HitTestBehavior.translucent,
            onTap: _poke,
          ),
        ),
        if (!singing) Center(child: _selectScreen(context, size)),
        if (singing && _flow.result == null) ...[
          if (s != null && _flow.lines.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: StageTwoLines(
                lines: _flow.lines,
                position: _flow.position,
                dim: backdrop.dim,
                effect: backdrop.effect,
                hold: Duration(milliseconds: backdrop.holdMs),
                fontScale: 1.0,
              ),
            ),
          if (s != null && !_flow.loading && _flow.lines.isEmpty)
            const Center(
              child: PartyStroked('This song has no words in it.', size: 26),
            ),
          if (_flow.loading)
            const Center(child: CircularProgressIndicator(color: partyPink)),
          // The name and the artist of the song, in the middle, as it starts.
          if (s != null && !_flow.loading && _flow.song != null) _intro(_flow.song!),
          _announcement(),
          _countdown(),
        ],
        if (_flow.result != null) Positioned.fill(child: PartyScoreCard(result: _flow.result!, onTap: _flow.next)),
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
        if (_side != _Side.keypad && _chrome)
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
    String? tooltip,
  }) => Material(
    color: const Color(0xE6202228),
    shape: const CircleBorder(),
    child: InkWell(
      key: k,
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Tooltip(
        message: tooltip ?? '',
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    ),
  );

  Widget _topBar(BuildContext context, bool singing) {
    final showButtons = _chrome;
    final song = _flow.song;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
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
        if (singing && song != null) ...[
          const SizedBox(width: 8),
          _reservedBadge(),
          const SizedBox(width: 12),
          Expanded(
            // Typing a number while a song plays shows that number and the song it stands for here; otherwise what is playing.
            child: Align(
              alignment: Alignment.centerLeft,
              child: ValueListenableBuilder<String>(
                valueListenable: _digits,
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
        ] else
          const Spacer(),
        const SizedBox(width: 8),
        if (showButtons) _invitePill(),
      ],
    );
  }

  static const _yellow = Color(0xFFFFC107);

  /// How long the song's name stays in the middle of the screen as it starts.
  static const _introMs = 8000;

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
                      const PartyStroked('NEXT UP', size: 28, color: _yellow),
                      const SizedBox(height: 6),
                      PartyStroked(a.singer, size: 72, color: partyPink),
                      PartyStroked(a.title, size: 44, maxLines: 2),
                      if (a.artist.isNotEmpty) PartyStroked(a.artist, size: 28, color: _yellow),
                    ],
                  ),
                ),
        ),
      );

  Widget _countdown() => IgnorePointer(
    child: ValueListenableBuilder<int>(
      valueListenable: _flow.count,
      builder: (_, n, __) => n == 0
          ? const SizedBox.shrink()
          : Center(
              child: PartyStroked(
                '$n',
                size: 140,
                color: _yellow,
                key: const Key('party-countdown'),
              ),
            ),
    ),
  );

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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PartyStroked(
                  song.title,
                  size: 44,
                  maxLines: 2,
                  key: const Key('party-intro-title'),
                ),
                if (song.artist.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  PartyStroked(
                    song.artist,
                    size: 28,
                    color: _yellow,
                    maxLines: 2,
                    key: const Key('party-intro-artist'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );

  // ---- the line at the top: now playing and what is reserved, taking turns ----

  /// Seconds the song has been going, less the time its name is in the middle (the line starts when that is over).
  /// 3, 2, 1 before a song (0: not counting).
  final _info = ValueNotifier<int>(-(_introMs ~/ 1000));
  Timer? _infoTimer;

  /// Each item shows this long, then the line is empty this long before the next.
  static const _infoShow = 5;
  static const _infoGap = 4;

  void _startInfo() {
    _infoTimer?.cancel();
    _info.value = -(_introMs ~/ 1000);
    _infoTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _info.value++,
    );
  }

  /// What the line says now: "Now playing", then the reserved songs one by one (null: nothing for the moment).
  Widget? _infoLine(PartySong song, int tick) {
    if (tick < 0 || tick % (_infoShow + _infoGap) >= _infoShow) return null;
    final reserved = _res.items;
    final at = (tick ~/ (_infoShow + _infoGap)) % (1 + reserved.length);
    if (at == 0) return _nowPlaying(song);
    final next = _byPath[reserved[at - 1]];
    final by = _res.singerOf(reserved[at - 1]) ?? _rules.hostName;
    return PartyMarquee(
      key: const Key('party-reserved-line'),
      parts: [
        StrokedPart(
          at == 1 ? 'Next:  ' : 'Then:  ',
          size: 15,
          weight: FontWeight.w600,
        ),
        if (next != null) ...[
          StrokedPart(padNumber(next.number), size: 22, color: partyPink),
          const StrokedPart('  –  ', size: 22),
        ],
        StrokedPart(next?.title ?? reserved[at - 1], size: 22),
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
      const StrokedPart('Now playing:  ', size: 15, weight: FontWeight.w600),
      StrokedPart(padNumber(song.number), size: 22, color: partyPink),
      const StrokedPart('  –  ', size: 22),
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
    final found = _byNumber[int.parse(typed)];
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
                'Invite • $n',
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
  Widget _selectScreen(BuildContext context, Size size) {
    final big = (size.shortestSide * 0.2).clamp(48.0, 120.0);
    return ValueListenableBuilder<String>(
      valueListenable: _digits,
      builder: (_, digits, __) {
        final song = digits.isEmpty ? null : _byNumber[int.parse(digits)];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(
              'Select a Song',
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
                        'No song $digits',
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
            if (digits.isEmpty)
              // Never taller than what the digits leave: it shrinks to fit.
              Flexible(
                child: ValueListenableBuilder(
                  valueListenable: _suggest,
                  builder: (_, list, __) => AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: list == null
                        ? const SizedBox.shrink()
                        : FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: min(900.0, size.width * 0.92), child: PartySuggestions(songs: list.songs, heading: list.recent ? 'RECENTLY PLAYED' : 'TRY ONE OF THESE', size: (big * 0.2).clamp(12.0, 24.0)))),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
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
