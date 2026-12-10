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
import 'announce_speech.dart';
import 'key_memory.dart';
import 'lyric_font.dart';
import 'karaoke_engine.dart';
import 'karaoke_playlists.dart';
import 'karaoke_keypad.dart' show ReservationsSheet;
import 'karaoke_reservations.dart';
import 'karaoke_session.dart';
import 'lyric_stage.dart';
import 'midi_file.dart';
import 'party_invite.dart';
import 'party_panels.dart';
import 'party_rules.dart';
import 'party_server.dart';
import 'party_suggest.dart';
import 'song_pack.dart' show readSongBytes;
import 'score_card.dart';
import 'score_sound.dart';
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
  final _now = ValueNotifier<({String title, String singer})?>(null);
  final _position = ValueNotifier<int>(0);
  final _awake = Completer<void>();

  bool _left = false;
  _Side _side = _Side.none;
  bool _chrome = true;
  Timer? _chromeTimer;
  Timer? _advance;

  KaraokeSession? _session;
  PartySong? _song;
  List<StageLine> _lines = const [];
  bool _loading = false;
  String? _error;
  bool _finishing = false;
  SongResult? _result;

  // The idle list: seconds the select screen has been left alone, the songs shown (null: none) and the songs played lately.
  int _idle = 0;
  Timer? _idleTimer;
  final ValueNotifier<({List<PartySong> songs, bool recent})?> _suggest = ValueNotifier(null);
  final List<String> _recent = [];

  // How much of the song was skipped over (ms): the position jumped ahead while it played.
  int _skippedMs = 0;
  int _lastMs = 0;

  /// What makes the sound: this phone, or a TV when one was connected.
  late KaraokeEngine _engine = widget.engine;
  TvKaraokeEngine? get _tvEngine => _engine is TvKaraokeEngine ? _engine as TvKaraokeEngine : null;
  String? _mirrored;
  String? _mirroredQueue;
  StreamSubscription<String>? _tvAsks;
  final ValueNotifier<({String singer, String title, String artist})?> _announcing = ValueNotifier(null);
  Timer? _cheerTimer;
  ScoreSound? _cheerSound;

  /// The TV is told what the stage shows between songs (the list, the score), once each time it changes.
  void _mirror() {
    final tv = _tvEngine;
    if (tv == null) return;
    final Map<String, Object?> now;
    final r = _result;
    final list = _suggest.value;
    final song = _song;
    final next = _announcing.value;
    final typed = _digits.value;
    if (r != null) {
      now = {'kind': 'score', 'singer': r.singer, 'title': r.title, 'score': r.score, 'votes': r.votes};
    } else if (song == null) {
      final found = _typed;
      now = {
        'kind': 'idle',
        if (typed.isNotEmpty) 'typed': typed,
        if (found != null) ...{'t': found.title, 'a': found.artist},
        if (list != null) ...{
          'heading': list.recent ? 'RECENTLY PLAYED' : 'TRY ONE OF THESE',
          'rows': [for (final s in list.songs) {'n': s.number, 't': s.title, 'a': s.artist}],
        },
      };
    } else if (next != null) {
      now = {'kind': 'next', 'singer': next.singer, 'title': next.title, 'artist': next.artist};
    } else if (_count.value > 0) {
      now = {'kind': 'count', 'n': _count.value};
    } else if (_loading) {
      now = {'kind': 'wait', 'title': song.title, 'artist': song.artist};
    } else {
      now = {'kind': 'none'};
    }
    // The video behind the words here plays behind them there too (a picture of this phone's does not go: the TV has its own).
    unawaited(tv.tellVideo(backdrop.kind == BackdropKind.video ? backdrop.path : null));
    String line(String path) {
      final s = _byPath[path];
      final by = _res.singerOf(path);
      return '${s == null ? path.split(RegExp(r'[\\/]')).last : '${padNumber(s.number)}  –  ${s.title}'}${by == null ? '' : '  ($by)'}';
    }

    final queue = (song?.title, [for (final p in _res.items) line(p)]);
    final waiting = queue.toString();
    if (waiting != _mirroredQueue) {
      _mirroredQueue = waiting;
      tv.tellQueue(queue.$1, queue.$2);
    }
    final key = now.toString();
    if (key == _mirrored) return;
    _mirrored = key;
    tv.tellParty(now);
  }

  /// The sound goes to a TV (or comes back to this phone). The song being sung finishes where it is; the next ones use the new sound.
  Future<void> _toTv() async {
    final connect = widget.connectTv;
    if (connect == null) return;
    final old = _tvEngine;
    if (old != null) {
      old.tellParty({'kind': 'none'});
      _engine = widget.engine;
      unawaited(_tvAsks?.cancel());
      unawaited(_carryOnFrom(old));
      unawaited(old.release());
      if (mounted) setState(() {});
      _say('Songs play on this phone again.');
      return;
    }
    final tv = await connect(context);
    if (tv == null || !mounted) {
      await tv?.release();
      return;
    }
    _useTv(tv);
  }

  /// Songs are sung on [tv] from now on.
  void _useTv(TvKaraokeEngine tv) {
    setState(() => _engine = tv);
    _mirrored = null;
    _mirroredQueue = null;
    unawaited(_tvAsks?.cancel());
    _tvAsks = tv.asks.listen(_tvAsked);
    _say('Songs will play on ${tv.tv}.');
    unawaited(tv.lost.then((_) {
      if (!mounted || !identical(_engine, tv)) return;
      setState(() => _engine = widget.engine);
      _say('The TV went away. Songs play on this phone again.');
      unawaited(_carryOnFrom(tv));
    }));
    _mirror();
  }

  /// What was pressed on the TV's remote that only the party can do.
  void _tvAsked(String what) {
    switch (what) {
      case 'next':
        unawaited(_stopButton());
      case 'tempoUp':
        unawaited(_tempo(1));
      case 'tempoDown':
        unawaited(_tempo(-1));
      case 'keyUp':
        unawaited(_key(1));
      case 'keyDown':
        unawaited(_key(-1));
    }
  }

  /// The song being sung on [tv] (which is gone, or let go) goes on from this phone, from where it was.
  Future<void> _carryOnFrom(KaraokeEngine tv) async {
    final old = _session;
    // One still being got ready finds out by itself (see [_begin]); one that has ended needs nothing.
    if (old == null || !identical(old.engine, tv) || old.loading || _finishing) return;
    await _carryOn(old);
  }

  Future<void> _carryOn(KaraokeSession old) async {
    final run = _run;
    final paused = !old.playing && old.error == null;
    final session = KaraokeSession(engine: widget.engine, file: old.file)
      ..key = old.key
      ..tempo = old.tempo;
    _follow(session);
    _session = session;
    final at = old.tick;
    old.dispose();
    try {
      await session.start(await widget.store.choice(), fromTick: at);
      if (paused && mounted && run == _run && identical(_session, session)) await session.togglePlay();
    } catch (_) {
      // It could not go on here either: Stop moves on to the next song.
    }
    if (mounted) setState(() {});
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
    for (final shown in [_digits, _announcing, _count, _suggest]) {
      shown.addListener(_mirror);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tv = mounted ? widget.linkedTv?.call() : null;
      if (tv != null) _useTv(tv);
    });
    unawaited(LyricFont.ensureLoaded());
    widget.server.hostControl = PartyHostControl(
      togglePlay: () async {
        final s = _session;
        if (s != null && !s.loading && _result == null) await s.togglePlay();
      },
      stop: _stopButton,
      playing: () => _session?.playing ?? false,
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
    final waiting = _song == null && !_starting && _result == null && _digits.value.isEmpty;
    if (!waiting || _rules.suggestAfter == 0) {
      _touched();
      return;
    }
    if (_suggest.value != null) return;
    if (++_idle < _rules.suggestAfter) return;
    final recent = _rules.suggestRecent ? [for (final p in _recent) if (_byPath[p] != null) _byPath[p]!] : <PartySong>[];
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
    _revealTimer?.cancel();
    _cheerTimer?.cancel();
    unawaited(_cheerSound?.dispose());
    unawaited(_tvAsks?.cancel());
    _announcing.dispose();
    _suggest.dispose();
    _digits.removeListener(_touched);
    _chromeTimer?.cancel();
    _toastTimer?.cancel();
    _infoTimer?.cancel();
    _info.dispose();
    _count.dispose();
    _rotateTimer?.cancel();
    unawaited(_voice?.dispose());
    unawaited(_scoreSound?.dispose());
    _advance?.cancel();
    final s = _session;
    if (s != null) {
      _rules.cancelSong();
      unawaited(s.engine.stop().catchError((_) {}));
      s.dispose();
    }
    // The TV is let go even with nothing being sung.
    final tv = _tvEngine;
    if (tv != null) {
      tv.tellParty({'kind': 'none'});
      unawaited(tv.release());
    }
    widget.onNow?.call(null);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    _digits.dispose();
    _now.dispose();
    _position.dispose();
    if (!_awake.isCompleted) _awake.complete();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _syncRotation();
    _autoStart();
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
          if (_song == null) {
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

  bool _starting = false;

  /// Counts the songs started and stopped: one that is still being got ready when this moves on gives up.
  int _run = 0;

  /// Nothing is being sung and a song is waiting (it was just reserved): it plays at once.
  void _autoStart() {
    if (_song != null || _starting || _result != null) return;
    final next = _res.next;
    if (next != null) unawaited(_startSong(next));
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
  ScoreSound? _scoreSound;

  /// Nothing is playing, being scored or waiting.
  bool get _quiet =>
      _song == null && !_starting && _result == null && _res.isEmpty;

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
    if (_song == null && !_starting && _result == null && _res.isEmpty) {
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
    final s = _session;
    if (s != null && !s.loading && !s.done && _result == null) {
      return s.togglePlay();
    }
    final song = _typed;
    if (song != null) {
      _digits.value = '';
      return _startSong(song.path);
    }
    if (_digits.value.isNotEmpty) {
      return _say('There is no song ${_digits.value}.');
    }
    // A second tap while a song is being got ready does not take the next one too.
    if (_starting) return;
    final next = _res.next;
    if (next == null) {
      return _say('Type a song number, or reserve songs first.');
    }
    await _startSong(next);
  }

  /// Stop ends the song being sung (no score) and the next reserved one starts; with none waiting the select screen comes back.
  Future<void> _stopButton() async {
    _advance?.cancel();
    if (_session == null && _result == null && !_starting) return;
    // Waiting for the score: it shows now. On the score card it just goes on.
    if (_pending != null) return _reveal(_pending);
    if (_result != null) return _afterScore();
    final run = ++_run;
    _starting = false;
    _rules.cancelSong();
    await _teardown();
    // Another song was started meanwhile.
    if (run != _run) return;
    if (mounted) {
      setState(() {
        _result = null;
        _song = null;
        _loading = false;
        _lines = const [];
      });
    }
    _now.value = null;
    widget.onNow?.call(null);
    _autoStart();
  }

  Future<void> _list() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ReservationsSheet(reservations: _res, onPlay: _startSong),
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

  // ---- singing ----

  Future<void> _teardown() async {
    _revealTimer?.cancel();
    _pending = null;
    _infoTimer?.cancel();
    if (mounted) {
      _count.value = 0;
      _announcing.value = null;
    }
    final s = _session;
    _session = null;
    if (s == null) return;
    // Gone first, so a song still being got ready does not start after it was stopped. It is stopped where it plays: a TV may
    // have been connected since.
    s.dispose();
    try {
      await s.engine.stop();
    } catch (_) {}
  }

  Future<void> _startSong(String path) async {
    final run = ++_run;
    _starting = true;
    try {
      await _begin(path, run);
    } finally {
      if (run == _run) _starting = false;
    }
    // A song that could not be opened leaves the stage empty: the next one waiting is tried.
    if (mounted && run == _run && _song == null) _autoStart();
  }

  Future<void> _begin(String path, int run) async {
    _advance?.cancel();
    _revealTimer?.cancel();
    _pending = null;
    final reserved = _res.items.contains(path);
    final who = reserved
        ? (_res.singerOf(path) ?? _rules.hostName)
        : _rules.hostName;
    _res.forget(path);
    if (_session != null) _rules.cancelSong();
    await _teardown();
    if (!mounted || run != _run) return;
    _skippedMs = 0;
    _lastMs = 0;
    _recent
      ..remove(path)
      ..insert(0, path);
    if (_recent.length > 20) _recent.removeLast();
    _touched();
    final song = _byPath[path];
    final title = song?.title ?? path.split(RegExp(r'[\\/]')).last;
    setState(() {
      _song =
          song ?? PartySong(number: 0, title: title, artist: '', path: path);
      _result = null;
      _error = null;
      _loading = true;
      _finishing = false;
      _lines = const [];
      _chrome = true;
    });
    _mirror();
    _armHide();
    _position.value = 0;
    try {
      final bytes = await readSongBytes(path);
      final file = MidiFile.parse(
        Uint8List.fromList(bytes),
        fallbackTitle: title,
      );
      if (!mounted || run != _run) return;
      final session = KaraokeSession(engine: _engine, file: file);
      // Where this song (or this singer) was left, in key and speed.
      final mem = await KeyMemory.recall(_rules.keyMemory, song: path, singer: who);
      if (!mounted || run != _run) return;
      if (mem != null) {
        session.key = mem.key;
        session.tempo = mem.tempo.clamp(KaraokeSession.tempoLow, KaraokeSession.tempoHigh);
      }
      _lines = [
        for (final l in file.lines)
          StageLine([
            for (final w in l.words)
              StageWord((file.secondsAt(w.tick) * 1000).round(), w.text),
          ]),
      ];
      _follow(session);
      _session = session;
      _rules.startSong(title: title, singer: who);
      _startInfo();
      if (_rules.bgvRotate && (_rules.bgvEvery == 0 || _bgvDue)) _rotateBgv();
      _bgvDue = false;
      _now.value = (title: title, singer: who);
      widget.onNow?.call(path);
      setState(() {});
      final choice = await widget.store.choice();
      if (_rules.announce) {
        _announcing.value = (singer: who, title: title, artist: song?.artist ?? '');
        if (_rules.announceSpeak) unawaited((widget.speak ?? sayAloud)('Next up: $who, $title'));
        await Future<void>.delayed(widget.announceFor);
        if (!mounted || !identical(_session, session)) return;
        _announcing.value = null;
      }
      if (_rules.countdown) {
        for (var n = 3; n >= 1; n--) {
          if (!mounted || !identical(_session, session)) return;
          _count.value = n;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        _count.value = 0;
        if (!mounted || !identical(_session, session)) return;
      }
      final sound = session.engine;
      if (sound is TvKaraokeEngine) sound.song = (title: title, artist: song?.artist ?? '');
      await session.start(choice);
      if (!mounted || !identical(_session, session)) return;
      // The TV went away while the song was being got ready.
      if (sound is TvKaraokeEngine && sound.isLost && session.error != null) await _carryOn(session);
      if (!mounted || run != _run) return;
      _armHide();
    } on MidiFormatException catch (e) {
      if (run != _run) return;
      _error = e.message;
      await _failed();
    } catch (_) {
      if (run != _run) return;
      _error = 'That song could not be opened.';
      await _failed();
    }
    if (mounted && run == _run) {
      setState(() => _loading = false);
      _mirror();
      if (_session case final s?) _tvEngine?.tellKey(s.key);
    }
  }

  /// The stage follows [session]: where the song is, and when it has ended.
  void _follow(KaraokeSession session) {
    session.addListener(() {
      if (!identical(_session, session)) return;
      final at = (session.file.secondsAt(session.tick) * 1000).round();
      if (at - _lastMs > 2500 && _lastMs > 0) _skippedMs += at - _lastMs;
      _lastMs = at;
      _position.value = at;
      if (session.done && !_finishing) {
        _finish();
      } else if (_rules.endAtWords && !_finishing && session.playing && _lines.isNotEmpty && _lines.last.words.isNotEmpty) {
        // The last words were sung a while ago: the rest of the file is only silence or a tail.
        final lastWord = _lines.last.words.last.ms;
        if (_position.value > lastWord + widget.endGrace.inMilliseconds) {
          _finish();
          unawaited(session.stop());
        }
      }
    });
  }

  Future<void> _failed() async {
    _rules.cancelSong();
    await _teardown();
    _now.value = null;
    widget.onNow?.call(null);
    if (mounted) {
      setState(() => _song = null);
      _say(_error ?? 'That song could not be played.');
    }
  }

  /// The song ended: it is scored, then the next one follows.
  void _finish() {
    _finishing = true;
    _infoTimer?.cancel();
    final sung = _lines.isEmpty || _lines.last.words.isEmpty ? 0 : _lines.last.words.last.ms;
    final stay = sung <= 0 ? 1.0 : (1 - _skippedMs / sung).clamp(0.0, 1.0);
    final result = _rules.finishSong(stay: stay);
    _now.value = null;
    widget.onNow?.call(null);
    // The score card comes a moment after the song ends (the setting), so the last words can be taken in.
    if (result == null || _rules.scoreDelay == 0) {
      _reveal(result);
    } else {
      _pending = result;
      _revealTimer?.cancel();
      _revealTimer = Timer(Duration(seconds: _rules.scoreDelay), () => _reveal(result));
    }
  }

  SongResult? _pending;
  Timer? _revealTimer;

  /// The score card shows (with its sound), and the wait for the next song starts.
  void _reveal(SongResult? result) {
    _revealTimer?.cancel();
    _pending = null;
    if (!mounted) return;
    setState(() {
      _result = result;
      _chrome = true;
    });
    _armHide();
    _mirror();
    if (result != null) unawaited((widget.playScore ?? (_scoreSound ??= ScoreSound()).play)());
    _cheerTimer?.cancel();
    // A good score is cheered once the number has counted up.
    if (result != null && result.score >= 80) {
      _cheerTimer = Timer(widget.cheerAfter, () => unawaited((widget.playCheer ?? (_cheerSound ??= ScoreSound(source: cheerSounds)).play)()));
    }
    _advance?.cancel();
    _advance = Timer(
      result == null ? const Duration(milliseconds: 1500) : widget.afterScore,
      _afterScore,
    );
  }

  Future<void> _afterScore() async {
    if (!mounted) return;
    _advance?.cancel();
    _cheerTimer?.cancel();
    unawaited(_scoreSound?.stop());
    unawaited(_cheerSound?.stop());
    final next = _res.next;
    if (next != null) {
      await _startSong(next);
      return;
    }
    await _teardown();
    if (mounted) {
      setState(() {
        _result = null;
        _song = null;
        _lines = const [];
      });
    }
  }

  Future<void> _key(int delta) async {
    final s = _session;
    if (s != null && !s.loading) {
      await s.setKey(s.key + delta);
      _tvEngine?.tellKey(s.key);
      _rememberKey(s);
    }
  }

  /// The key and speed of the song being sung are kept for next time (as the setting says).
  void _rememberKey(KaraokeSession s) {
    final song = _song;
    if (song == null) return;
    unawaited(KeyMemory.save(_rules.keyMemory, song: song.path, singer: _rules.singerNow ?? _rules.hostName, key: s.key, tempo: s.tempo));
  }

  Future<void> _tempo(int delta) async {
    final s = _session;
    if (s == null || s.loading) return;
    final steps = ((s.tempo - 1) / 0.05).round() + delta;
    await s.setTempo(
      (1 + steps * 0.05).clamp(
        KaraokeSession.tempoLow,
        KaraokeSession.tempoHigh,
      ),
    );
    _rememberKey(s);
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
    final song = _song;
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
    _run++;
    _advance?.cancel();
    _rules.cancelSong();
    await _teardown();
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
                  now: _now,
                  onReserve: (s) => _reserve(s),
                  onEnd: _end,
                  onSounds: widget.onSounds,
                  onReport: _report,
                  onTv: widget.connectTv == null ? null : _toTv,
                  onLists: widget.playlists == null ? null : _lists,
                  onRemote: _remote,
                  tvName: _tvEngine?.tv,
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
                    if (_session != null) _session!,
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
    final s = _session;
    final key = s?.key ?? 0;
    final pct = s == null ? 0 : ((s.tempo - 1) * 100).round();
    return PartyKeypadPanel(
      keyText: key > 0 ? '+$key' : '$key',
      tempoText: pct == 0 ? '0' : (pct > 0 ? '+$pct%' : '$pct%'),
      canTune: s != null && !s.loading,
      onKey: _key,
      onTempo: _tempo,
      onDigit: _press,
      onDelete: _delete,
      onClear: () => _digits.value = '',
      onReserve: () => _reserveTyped(first: false),
      onFirst: _rules.allowFirst ? () => _reserveTyped(first: true) : null,
      onList: _list,
      onBackground: _background,
      onPlay: _playButton,
      onStop: _stopButton,
      playing: s != null && s.playing && _result == null,
      listCount: _res.length,
    );
  }

  Widget _stage(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final s = _session;
    final singing = _song != null;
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
        if (singing && _result == null) ...[
          if (s != null && _lines.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: StageTwoLines(
                lines: _lines,
                position: _position,
                dim: backdrop.dim,
                effect: backdrop.effect,
                hold: Duration(milliseconds: backdrop.holdMs),
                fontScale: 1.0,
              ),
            ),
          if (s != null && !_loading && _lines.isEmpty)
            const Center(
              child: PartyStroked('This song has no words in it.', size: 26),
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: partyPink)),
          // The name and the artist of the song, in the middle, as it starts.
          if (s != null && !_loading && _song != null) _intro(_song!),
          _announcement(),
          _countdown(),
        ],
        if (_result != null) Positioned.fill(child: PartyScoreCard(result: _result!, onTap: _afterScore)),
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
    final song = _song;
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
          valueListenable: _announcing,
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
      valueListenable: _count,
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
      valueListenable: _position,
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
  final _count = ValueNotifier<int>(0);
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
