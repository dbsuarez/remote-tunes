/// The karaoke screen: the words of the song, big, with the one being sung lit word by word, and the controls along the
/// bottom. It turns to landscape when the phone is turned; the rest of the app stays upright.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/pip.dart';
import '../../core/screen_awake.dart';
import 'karaoke_engine.dart';
import 'karaoke_library.dart' show songNameOf;
import 'karaoke_practice.dart';
import 'melody_controls.dart';
import 'melody_memory.dart';
import 'karaoke_reservations.dart';
import 'song_pack.dart' show PackSong, SongPack, isPackPath, readSongBytes;
import 'karaoke_session.dart';
import 'lyric_look.dart';
import 'lyric_stage.dart';
import 'midi_file.dart';
import '../tv/tv_karaoke_engine.dart';
import '../tv/tv_picker.dart';
import 'stage_backdrop.dart';
import 'soundfont_store.dart';
import '../../core/widgets/playback_widgets.dart';
import '../../core/app_orientation.dart';

class KaraokePlayerScreen extends StatefulWidget {
  const KaraokePlayerScreen({super.key, required this.path, required this.engine, required this.store, this.bytes, this.songs = const [], this.queue = const [], this.pickFile, this.onSong, this.connectTv, this.reservations, this.recorder});

  /// The microphone (a test passes its own).
  final SingRecorder? recorder;

  final String path;

  /// The songs of the library, for the list that slides in on the full screen (a tap on one plays it).
  final List<String> songs;

  /// A playlist being played: the songs in the order they play. One ends and the next starts (empty: one song).
  final List<String> queue;

  /// Told which song is playing now (at the start, and each time another one is chosen on this screen).
  final ValueChanged<String>? onSong;

  /// The songs reserved on the keypad: they play first, one after the other, whatever else was queued.
  final KaraokeReservations? reservations;

  /// Chooses a picture or video file for behind the words.
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;
  final KaraokeEngine engine;
  final SoundfontStore store;

  /// Finds a TV and connects to it (null: no TV button is shown). The phone passes [connectToTv]; a test its own.
  final Future<TvKaraokeEngine?> Function(BuildContext context)? connectTv;

  /// The file's bytes when they are already in hand (tests); otherwise they are read from [path].
  final Uint8List? bytes;

  @override
  State<KaraokePlayerScreen> createState() => _KaraokePlayerScreenState();
}

class _KaraokePlayerScreenState extends State<KaraokePlayerScreen>
    with StageBackdropHolder<KaraokePlayerScreen>, WidgetsBindingObserver {
  KaraokeSession? _session;
  late String _path = widget.path;

  /// What makes the sound: this phone's, or a TV's while the words are shown there.
  late KaraokeEngine _engine = widget.engine;
  TvKaraokeEngine? get _tv => _engine is TvKaraokeEngine ? _engine as TvKaraokeEngine : null;
  StreamSubscription<String>? _asks;
  int _toldKey = 0;
  bool _advancing = false;

  List<String> get _queue => widget.queue;
  int get _at => _queue.indexOf(_path);
  bool get _hasNext => _queue.length > 1 && _at >= 0 && _at < _queue.length - 1;

  // The buttons for the previous and the next song: along the playlist being played, or else along the list the song came from
  // (the song ends on its own at the end of a single song; the buttons only move when pressed).
  List<String> get _nav => _queue.length > 1 ? _queue : widget.songs;
  int get _navAt => _nav.indexOf(_path);
  String? get _navPrevious => _navAt > 0 ? _nav[_navAt - 1] : null;
  String? get _navNext => widget.reservations?.next ?? (_navAt >= 0 && _navAt < _nav.length - 1 ? _nav[_navAt + 1] : null);

  /// Goes to the next song: the first reserved one, else the next of the list.
  Future<void> _goNext() async {
    final reserved = widget.reservations?.takeNext();
    final target = reserved ?? _navNext;
    if (target != null) await _switchTo(target);
  }

  void _reservationsChanged() {
    if (mounted) setState(() {});
  }
  /// The buttons for practising show.
  bool _practice = false;
  late final _recording = PracticeRecording(recorder: widget.recorder);

  /// The song in the numbered pack: its name there is right, while the one inside the file can be a leftover ("Effect Control").
  PackSong? get _packSong => isPackPath(_path) ? SongPack.current?.byPath(_path) : null;

  String get _title {
    final own = _packSong?.title ?? _session?.file.title ?? '';
    return own.isNotEmpty ? own : songNameOf(_path);
  }

  String get _artist => _packSong?.artist ?? _session?.file.artist ?? '';

  String get _songName => _packSong?.label ?? _title;

  Future<void> _record() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (_recording.on) return _endRecording();
    final why = await _recording.start(_songName);
    if (!mounted) return;
    if (why != null) {
      messenger?.showSnackBar(SnackBar(content: Text(why)));
      return;
    }
    final s = _session;
    if (_recording.on && s != null && !s.playing && !s.loading) await s.togglePlay();
  }

  Future<void> _endRecording() async {
    final path = await _recording.stop();
    if (path == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: const Text('The recording is kept.'), persist: false, action: SnackBarAction(label: 'Listen', onPressed: () => unawaited(_recordings()))));
  }

  Future<void> _recordings() async {
    final s = _session;
    if (s != null && s.playing) await s.togglePlay();
    if (mounted) await showRecordings(context);
  }

  Widget _practiceRow(KaraokeSession s) => PracticeRow(session: s, recording: _recording, onRecord: _record, onRecordings: _recordings);

  String? _error;
  final _position = ValueNotifier<int>(0);
  List<StageLine> _stageLines = const [];
  bool _full = false;
  final _awake = Completer<void>();
  bool _dragging = false;
  double _dragValue = 0;

  @override
  void initState() {
    super.initState();
    // This screen always turns with the phone (also when the app is kept upright).
    AppOrientation.hold(this, AppOrientation.turnable);
    unawaited(ScreenAwake.during(() => _awake.future));
    WidgetsBinding.instance.addObserver(this);
    widget.reservations?.addListener(_reservationsChanged);
    widget.onSong?.call(_path);
    _open();
  }

  /// The phone was locked (or the app left): the words cannot be read, so the song waits, unless the owner chose
  /// otherwise in Settings. A song playing on a TV carries on there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android gives no microphone to an app that is not on the screen.
    if (state == AppLifecycleState.paused) unawaited(_endRecording());
    if (state != AppLifecycleState.paused || _tv != null) return;
    unawaited(() async {
      var keep = false;
      try {
        keep = (await SharedPreferences.getInstance()).getBool(karaokeWhenLockedKey) ?? false;
      } catch (_) {}
      final session = _session;
      if (!keep && mounted && session != null && session.playing) await session.togglePlay();
    }());
  }

  Future<void> _open() async {
    try {
      final bytes = (_path == widget.path ? widget.bytes : null) ?? await readSongBytes(_path);
      final file = MidiFile.parse(Uint8List.fromList(bytes), fallbackTitle: songNameOf(_path));
      if (!mounted) return;
      final session = KaraokeSession(engine: _engine, file: file, melody: _melodyChoice, song: _path);
      // The words with the time each is sung in the song (not in ticks, which follow the speed).
      _stageLines = [
        for (final l in file.lines) StageLine([for (final w in l.words) StageWord((file.secondsAt(w.tick) * 1000).round(), w.text)]),
      ];
      if (_resumeAt == 0) unawaited(LyricLook.nextSong());
      _position.value = 0;
      session.addListener(() {
        if (session.key != _toldKey) {
          _toldKey = session.key;
          _tv?.tellKey(session.key);
        }
        _position.value = (file.secondsAt(session.tick) * 1000).round();
        if (session.done && _recording.on) unawaited(_endRecording());
        // The song ended: the next one of the playlist follows after a moment.
        if (session.done && (_hasNext || widget.reservations?.next != null) && !_advancing) {
          _advancing = true;
          Future<void>.delayed(const Duration(milliseconds: 1500), () async {
            if (mounted && identical(_session, session) && session.done) {
              final reserved = widget.reservations?.takeNext();
              if (reserved != null) {
                await _switchTo(reserved);
              } else if (_hasNext) {
                await _switchTo(_queue[_at + 1]);
              }
            }
            _advancing = false;
          });
        }
      });
      setState(() => _session = session);
      // Playing here, leaving the app can shrink the words into the small window; on a TV they are there already.
      unawaited(_tv == null ? Pip.want(this) : Pip.release(this));
      _tv?.song = (title: _packSong?.title ?? (file.title.isEmpty ? songNameOf(_path) : file.title), artist: _packSong?.artist ?? file.artist);
      await session.start(await widget.store.choice(), fromTick: _resumeAt);
      _resumeAt = 0;
      if (_carryTempo != 1) await session.setTempo(_carryTempo);
      if (_carryKey != 0) await session.setKey(_carryKey);
      session
        ..loopFrom = _carryFrom
        ..loopTo = _carryTo;
      _carryFrom = _carryTo = null;
      _carryTempo = 1;
      _carryKey = 0;
      _toldKey = 0;
      _tv?.tellKey(session.key);
      _tv?.tellMelody(session.hasMelody ? session.melodyLevel : null);
    } on MidiFormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'That song could not be opened.');
    }
  }

  /// Plays another song of the list, here and now.
  /// The tick to start the next session from (moving the sound to a TV, or back, goes on from the same place).
  int _resumeAt = 0;
  double _carryTempo = 1;
  int _carryKey = 0;
  int? _carryFrom, _carryTo;

  /// How loud the melody was set last here: the songs after it start so too (null: as the setting says).
  int? _melodyChoice;

  /// The guide melody of the song one step louder: 0, 25, 50, 75, 100 % and round again.
  Future<void> _nextMelody(KaraokeSession s) async {
    if (!s.hasMelody || s.loading) return;
    _melodyChoice = nextMelodyLevel(s.melodyLevel);
    await s.setMelodyLevel(_melodyChoice!);
    _tv?.tellMelody(s.melodyLevel);
  }

  /// Which instruments are the melody of this song (kept for it).
  void _chooseMelody(KaraokeSession s) {
    unawaited(showMelodyChooser(context, file: s.file, current: s.melodyChannels, onChoose: (channels) async {
      await MelodyMemory.save(_path, channels);
      await s.setMelodyChannels(channels ?? s.file.melody.channels);
      _tv?.tellMelody(s.hasMelody ? s.melodyLevel : null);
    }));
  }

  /// The melody button: each tap makes the melody one step louder (100 goes to 0), hold to choose the instrument.
  Widget _melodyButton(KaraokeSession s) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final off = s.hasMelody && !s.melodyOn;
          final says = !s.hasMelody
              ? 'No melody found: tap to choose its instrument'
              : 'Melody at ${melodyLevelLabel(s.melodyLevel)}: tap for ${melodyLevelLabel(nextMelodyLevel(s.melodyLevel))}, hold to choose the instrument';
          // No tooltip: a hold is for choosing the instrument (the words are read out instead).
          return Semantics(
            button: true,
            label: says,
            child: InkResponse(
              key: const Key('karaoke-melody'),
              radius: 22,
              onTap: s.loading ? null : (s.hasMelody ? () => _nextMelody(s) : () => _chooseMelody(s)),
              onLongPress: s.loading ? null : () => _chooseMelody(s),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                    off ? Icons.music_off_rounded : (s.hasMelody ? Icons.music_note_rounded : Icons.music_note_outlined),
                    color: off ? Theme.of(context).colorScheme.primary : (s.hasMelody ? null : Colors.white38),
                  ),
                  if (s.hasMelody)
                    Text(melodyLevelLabel(s.melodyLevel),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: off ? Theme.of(context).colorScheme.primary : null)),
                ]),
              ),
            ),
          );
        },
      );

  /// The sound goes to a TV: the song carries on from the same second, there.
  Future<void> _toTv() async {
    final connect = widget.connectTv;
    final old = _session;
    if (connect == null || old == null) return;
    final tv = await connect(context);
    if (tv == null || !mounted) {
      await tv?.release();
      return;
    }
    await _moveTo(tv);
    _asks = tv.asks.listen(_asked);
    unawaited(tv.lost.then((_) {
      if (!mounted || !identical(_engine, tv)) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('The TV went away. Playing here again.')));
      unawaited(_backHere());
    }));
  }

  /// The sound comes back to this phone.
  Future<void> _backHere() async {
    final tv = _tv;
    if (tv == null) return;
    await _asks?.cancel();
    _asks = null;
    await _moveTo(widget.engine);
    await tv.release();
  }

  /// Another engine makes the sound from now on, from where the song is.
  Future<void> _moveTo(KaraokeEngine engine) async {
    final old = _session;
    _resumeAt = old?.tick ?? 0;
    _carryTempo = old?.tempo ?? 1;
    _carryKey = old?.key ?? 0;
    if (old != null && old.hasMelody) _melodyChoice = old.melodyLevel;
    _carryFrom = old?.loopFrom;
    _carryTo = old?.loopTo;
    try {
      await _engine.stop();
    } catch (_) {}
    old?.dispose();
    if (!mounted) return;
    setState(() {
      _session = null;
      _engine = engine;
    });
    await _open();
  }

  /// What was pressed on the TV's remote that only this phone keeps.
  void _asked(String what) {
    final s = _session;
    if (s == null || s.loading) return;
    switch (what) {
      case 'next':
        if (_navNext != null) unawaited(_goNext());
      case 'previous':
        if (_navPrevious != null) unawaited(_switchTo(_navPrevious!));
      case 'tempoUp':
        unawaited(s.setTempo((s.tempo + 0.1).clamp(KaraokeSession.tempoLow, KaraokeSession.tempoHigh)));
      case 'tempoDown':
        unawaited(s.setTempo((s.tempo - 0.1).clamp(KaraokeSession.tempoLow, KaraokeSession.tempoHigh)));
      case 'keyUp':
        unawaited(s.setKey(s.key + 1).then((_) => _tv?.tellKey(s.key)));
      case 'keyDown':
        unawaited(s.setKey(s.key - 1).then((_) => _tv?.tellKey(s.key)));
      case 'melody':
        unawaited(_nextMelody(s));
    }
  }

  Future<void> _switchTo(String path) async {
    if (path == _path) return;
    unawaited(_endRecording());
    widget.onSong?.call(path);
    final old = _session;
    setState(() {
      _session = null;
      _path = path;
      _error = null;
    });
    try {
      await _engine.stop();
    } catch (_) {}
    old?.dispose();
    await _open();
  }

  void _setFull(bool on) {
    setState(() => _full = on);
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    widget.reservations?.removeListener(_reservationsChanged);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(Pip.release(this));
    if (_full) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _position.dispose();
    AppOrientation.release(this);
    final s = _session;
    if (s != null) unawaited(_engine.stop().catchError((_) {}));
    s?.dispose();
    _recording.dispose();
    unawaited(_asks?.cancel());
    if (_tv != null) unawaited(_tv!.release());
    if (!_awake.isCompleted) _awake.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return ValueListenableBuilder<bool>(
      valueListenable: Pip.showing,
      builder: (context, small, _) => small && Pip.wanted(this)
          ? _pipView()
          : PopScope(
              canPop: !_full,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _setFull(false);
              },
              child: _full ? _fullScreen(context, session) : _normal(context, session),
            ),
    );
  }

  /// In the small window: like a karaoke screen, the background with the two lines at the bottom, and no buttons.
  Widget _pipView() {
    final s = _session;
    final ready = s != null && !s.loading && s.error == null;
    // A tap that reaches the app brings the full screen back (some phones then show no menu of their own).
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(Pip.expand()),
      child: PipScaled(
      key: const Key('karaoke-pip'),
      shape: const Size(640, 360),
      child: Stack(
        fit: StackFit.expand,
        children: [
          StageBackdropView(backdrop: backdrop),
          if (ready && _stageLines.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: StageTwoLines(lines: _stageLines, position: _position, dim: backdrop.dim, effect: backdrop.effect, hold: Duration(milliseconds: backdrop.holdMs)),
            ),
        ],
      ),
    ),
    );
  }

  /// Only the words, over the background.
  Widget _fullScreen(BuildContext context, KaraokeSession? session) {
    // A song that is started (the first, or another one chosen on this screen) is loading for a moment, and the words are
    // there when it is done: this redraws then, not only when the screen is told something.
    if (session == null) return _fullBody(context, null);
    return ListenableBuilder(listenable: session, builder: (context, _) => _fullBody(context, session));
  }

  Widget _fullBody(BuildContext context, KaraokeSession? session) {
    final ready = session != null && !session.loading && session.error == null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          LyricStage(
            lines: ready ? _stageLines : const [],
            position: _position,
            backdrop: backdrop,
            portrait: isUpright,
            onBackdrop: changeBackdrop,
            onBackdropSettings: reloadBackdrop,
            onClose: () => _setFull(false),
            title: _title,
            introTitle: _title,
            introArtist: _artist,
            emptyText: ready ? 'This song has no words in it.' : '',
            pickFile: widget.pickFile,
            songsPanel: (_queue.isEmpty ? widget.songs : _queue).isEmpty
                ? null
                : (ctx, close) => _SongsPanel(
                      songs: _queue.isEmpty ? widget.songs : _queue,
                      current: _path,
                      onPick: (path) {
                        close();
                        _switchTo(path);
                      },
                    ),
            transport: ready ? _stageTransport(session) : null,
            controls: ready ? _stageExtras(context, session) : null,
          ),
          if (_error == null && (session == null || session.loading))
            const IgnorePointer(child: Center(child: CircularProgressIndicator())),
          if ((_error ?? session?.error) != null)
            Center(child: Padding(padding: const EdgeInsets.all(24), child: Text((_error ?? session?.error)!, key: const Key('karaoke-error'), textAlign: TextAlign.center))),
        ],
      ),
    );
  }

  /// The buttons in the middle of the full screen's bar: previous song, play, next song.
  Widget _stageTransport(KaraokeSession s) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(key: const Key('karaoke-prev-song'), tooltip: 'Previous song', onPressed: _navPrevious == null ? null : () => _switchTo(_navPrevious!), icon: const Icon(Icons.skip_previous_rounded)),
            IconButton.filled(
              key: const Key('karaoke-play'),
              tooltip: s.playing ? 'Pause' : 'Play',
              onPressed: s.togglePlay,
              icon: Icon(s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            IconButton(key: const Key('karaoke-next-song'), tooltip: 'Next song', onPressed: _navNext == null ? null : () => _goNext(), icon: const Icon(Icons.skip_next_rounded)),
            _melodyButton(s),
            if (widget.connectTv != null) _tvButton(),
            if (_tv == null) const PipButton(),
          ],
        ),
      );

  /// Under that row: volume, speed and key.
  Widget _stageExtras(BuildContext context, KaraokeSession s) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final tempo = _LiveSlider(
            label: 'Speed',
            valueText: '${s.tempo.toStringAsFixed(2)}×',
            sliderKey: const Key('karaoke-tempo'),
            value: s.tempo,
            min: KaraokeSession.tempoLow,
            max: KaraokeSession.tempoHigh,
            divisions: 30,
            onEnd: s.setTempo,
            reset: () => s.setTempo(1),
            resetKey: const Key('karaoke-tempo-reset'),
          );
          final key = _LiveSlider(
            label: 'Key',
            valueText: s.key > 0 ? '+${s.key}' : '${s.key}',
            sliderKey: const Key('karaoke-key'),
            value: s.key.toDouble(),
            min: -KaraokeSession.keyMost.toDouble(),
            max: KaraokeSession.keyMost.toDouble(),
            divisions: KaraokeSession.keyMost * 2,
            onEnd: (v) => s.setKey(v.round()),
            reset: () => s.setKey(0),
            resetKey: const Key('karaoke-key-reset'),
          );
          final volume = _LiveSlider(
            label: 'Volume',
            valueText: '${(s.volume * 100).round()}%',
            format: (v) => '${(v * 100).round()}%',
            sliderKey: const Key('karaoke-volume'),
            value: s.volume,
            min: 0,
            max: 1,
            divisions: 20,
            onEnd: s.setVolume,
            reset: () => s.setVolume(KaraokeSession.defaultVolume),
            resetKey: const Key('karaoke-volume-reset'),
          );
          final sliders = MediaQuery.sizeOf(context).width >= 600
              ? Row(children: [Expanded(child: volume), Expanded(child: tempo), Expanded(child: key)])
              : Column(children: [volume, tempo, key]);
          return _practice ? Column(mainAxisSize: MainAxisSize.min, children: [_practiceRow(s), sliders]) : sliders;
        },
      );

  /// The TV button: tap to choose a TV; while the song is on one, tap to play it here again.
  Widget _tvButton() => IconButton(
        key: const Key('karaoke-tv'),
        tooltip: _tv == null ? 'Show on a TV' : 'On ${_tv!.tv}: tap to play here again',
        icon: Icon(_tv == null ? Icons.cast_rounded : Icons.cast_connected_rounded),
        onPressed: _session == null ? null : (_tv == null ? _toTv : _backHere),
      );

  Widget _normal(BuildContext context, KaraokeSession? session) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 44,
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.connectTv != null) _tvButton(),
          if (session != null && _tv == null) const PipButton(),
          if (session != null) _melodyButton(session),
          IconButton(key: const Key('karaoke-practice'), tooltip: 'Practice', isSelected: _practice, selectedIcon: Icon(Icons.school_rounded, color: Theme.of(context).colorScheme.primary), icon: const Icon(Icons.school_outlined), onPressed: session == null ? null : () => setState(() => _practice = !_practice)),
          IconButton(key: const Key('karaoke-full'), tooltip: 'Full screen', icon: const Icon(Icons.fullscreen_rounded), onPressed: session == null ? null : () => _setFull(true)),
          if (session != null && _packSong == null && _artist.isNotEmpty)
            Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text(_artist, style: Theme.of(context).textTheme.bodySmall))),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, key: const Key('karaoke-error'), textAlign: TextAlign.center)))
          : session == null
              ? const Center(child: CircularProgressIndicator())
              : ListenableBuilder(listenable: session, builder: (context, _) => _body(context, session)),
    );
  }

  Widget _body(BuildContext context, KaraokeSession s) {
    if (s.error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.error!, key: const Key('karaoke-error'), textAlign: TextAlign.center)));
    }
    return OrientationBuilder(
      builder: (context, orientation) {
        final wide = orientation == Orientation.landscape;
        return Column(
          children: [
            Expanded(child: _lyrics(context, s, wide)),
            _controls(context, s, wide),
          ],
        );
      },
    );
  }

  Widget _lyrics(BuildContext context, KaraokeSession s, bool wide) {
    final theme = Theme.of(context);
    if (s.loading) {
      return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Loading the sounds…')]));
    }
    if (s.file.lines.isEmpty) {
      return Center(child: Text('This song has no words in it.', key: const Key('karaoke-nowords'), style: theme.textTheme.titleMedium));
    }
    // The words scroll up as they are sung, the last line sung staying above the one being sung.
    return StageWords(lines: _stageLines, position: _position, fontScale: wide ? 1 : 0.85);
  }

  Widget _controls(BuildContext context, KaraokeSession s, bool wide) {
    final f = s.file;
    final total = f.totalSeconds;
    final shownValue = _dragging ? _dragValue : s.tick.toDouble();
    final position = Row(
      children: [
        SizedBox(width: 44, child: Text(formatDuration((f.secondsAt(shownValue.round())).round()), key: const Key('karaoke-time'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)),
        Expanded(
          child: Slider(
            key: const Key('karaoke-position'),
            value: shownValue.clamp(0, f.totalTicks.toDouble()),
            max: f.totalTicks.toDouble(),
            onChanged: s.loading ? null : (v) => setState(() {
                  _dragging = true;
                  _dragValue = v;
                }),
            onChangeEnd: (v) async {
              setState(() => _dragging = false);
              await s.seekTo(v.round());
            },
          ),
        ),
        SizedBox(width: 44, child: Text(formatDuration(total.round()), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
    final transport = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(key: const Key('karaoke-prev-song'), tooltip: 'Previous song', icon: const Icon(Icons.skip_previous_rounded), onPressed: _navPrevious == null ? null : () => _switchTo(_navPrevious!)),
        IconButton(key: const Key('karaoke-back'), tooltip: 'Back 10 seconds', icon: const Icon(Icons.replay_10_rounded), onPressed: s.loading ? null : () => s.skip(-10)),
        IconButton.filled(
          key: const Key('karaoke-play'),
          tooltip: s.playing ? 'Pause' : 'Play',
          iconSize: 32,
          onPressed: s.loading ? null : s.togglePlay,
          icon: Icon(s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        IconButton(key: const Key('karaoke-stop'), tooltip: 'Stop', icon: const Icon(Icons.stop_rounded), onPressed: s.loading ? null : s.stop),
        IconButton(key: const Key('karaoke-forward'), tooltip: 'Forward 10 seconds', icon: const Icon(Icons.forward_10_rounded), onPressed: s.loading ? null : () => s.skip(10)),
        IconButton(key: const Key('karaoke-next-song'), tooltip: 'Next song', icon: const Icon(Icons.skip_next_rounded), onPressed: _navNext == null ? null : () => _goNext()),
      ],
    );
    final tempo = _slider(
      label: 'Speed',
      valueText: '${s.tempo.toStringAsFixed(2)}×',
      sliderKey: const Key('karaoke-tempo'),
      value: s.tempo,
      min: KaraokeSession.tempoLow,
      max: KaraokeSession.tempoHigh,
      divisions: 30,
      onEnd: s.setTempo,
      reset: () => s.setTempo(1),
      resetKey: const Key('karaoke-tempo-reset'),
    );
    final key = _slider(
      label: 'Key',
      valueText: s.key > 0 ? '+${s.key}' : '${s.key}',
      sliderKey: const Key('karaoke-key'),
      value: s.key.toDouble(),
      min: -KaraokeSession.keyMost.toDouble(),
      max: KaraokeSession.keyMost.toDouble(),
      divisions: KaraokeSession.keyMost * 2,
      onEnd: (v) => s.setKey(v.round()),
      reset: () => s.setKey(0),
      resetKey: const Key('karaoke-key-reset'),
    );
    final volume = _slider(
      label: 'Volume',
      valueText: '${(s.volume * 100).round()}%',
      format: (v) => '${(v * 100).round()}%',
      sliderKey: const Key('karaoke-volume'),
      value: s.volume,
      min: 0,
      max: 1,
      divisions: 20,
      onEnd: s.setVolume,
      reset: () => s.setVolume(KaraokeSession.defaultVolume),
      resetKey: const Key('karaoke-volume-reset'),
    );
    return Material(
      color: Colors.black26,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: wide
              ? Row(
                  children: [
                    Expanded(flex: 5, child: Column(mainAxisSize: MainAxisSize.min, children: [position, transport, if (_practice) _practiceRow(s)])),
                    Expanded(flex: 4, child: Column(mainAxisSize: MainAxisSize.min, children: [volume, tempo, key])),
                  ],
                )
              : Column(mainAxisSize: MainAxisSize.min, children: [position, transport, if (_practice) _practiceRow(s), volume, tempo, key]),
        ),
      ),
    );
  }

  Widget _slider({
    required String label,
    required String valueText,
    required Key sliderKey,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required Future<void> Function(double) onEnd,
    required VoidCallback reset,
    required Key resetKey,
    String Function(double)? format,
  }) =>
      _LiveSlider(label: label, valueText: valueText, sliderKey: sliderKey, value: value, min: min, max: max, divisions: divisions, onEnd: onEnd, reset: reset, resetKey: resetKey, format: format);
}

/// A slider that follows the finger at once and sends its value when the finger is lifted.
class _LiveSlider extends StatefulWidget {
  const _LiveSlider({
    required this.label,
    required this.valueText,
    required this.sliderKey,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onEnd,
    required this.reset,
    required this.resetKey,
    this.format,
  });

  /// How the value reads while the finger moves it (the default suits speed and key).
  final String Function(double)? format;

  final String label;
  final String valueText;
  final Key sliderKey;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Future<void> Function(double) onEnd;
  final VoidCallback reset;
  final Key resetKey;

  @override
  State<_LiveSlider> createState() => _LiveSliderState();
}

class _LiveSliderState extends State<_LiveSlider> {
  double? _held;

  @override
  Widget build(BuildContext context) {
    final v = _held ?? widget.value;
    final text = _held == null ? widget.valueText : widget.format?.call(v) ?? (widget.max <= 2.5 ? '${v.toStringAsFixed(2)}×' : (v.round() > 0 ? '+${v.round()}' : '${v.round()}'));
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          SizedBox(width: 48, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(widget.label, maxLines: 1, style: Theme.of(context).textTheme.bodySmall))),
          Expanded(
            child: Slider(
              key: widget.sliderKey,
              value: v.clamp(widget.min, widget.max),
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              onChanged: (x) => setState(() => _held = x),
              onChangeEnd: (x) async {
                await widget.onEnd(x);
                if (mounted) setState(() => _held = null);
              },
            ),
          ),
          InkWell(
            key: widget.resetKey,
            onTap: widget.reset,
            child: SizedBox(width: 48, child: Text(text, textAlign: TextAlign.center)),
          ),
        ],
      ),
    );
  }
}

/// The list of songs that slides in on the full screen: a search box and the songs; a tap plays one.
class _SongsPanel extends StatefulWidget {
  const _SongsPanel({required this.songs, required this.current, required this.onPick});

  final List<String> songs;
  final String current;
  final ValueChanged<String> onPick;

  @override
  State<_SongsPanel> createState() => _SongsPanelState();
}

class _SongsPanelState extends State<_SongsPanel> {
  String _words = '';
  final _searchBox = TextEditingController();
  static const _rowHeight = 48.0;

  // Opens with the song that is playing in view (it is marked as the selected one).
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _offsetOfCurrent());

  double _offsetOfCurrent() {
    final at = widget.songs.indexOf(widget.current);
    return at <= 2 ? 0 : (at - 2) * _rowHeight;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchBox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = _words.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shown = [for (final s in widget.songs) if (words.every((w) => songNameOf(s).toLowerCase().contains(w))) s];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            key: const Key('stage-search'),
            controller: _searchBox,
            decoration: InputDecoration(
              hintText: 'Search ${widget.songs.length} songs',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _words.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('stage-search-clear'),
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchBox.clear();
                        setState(() => _words = '');
                      },
                    ),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
            ),
            onChanged: (v) => setState(() => _words = v),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _rowHeight,
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final path = shown[i];
              final on = path == widget.current;
              return ListTile(
                key: ValueKey('stage-song-$path'),
                dense: true,
                selected: on,
                leading: Icon(on ? Icons.graphic_eq_rounded : Icons.music_note_rounded),
                title: Text(songNameOf(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => widget.onPick(path),
              );
            },
          ),
        ),
      ],
    );
  }
}
