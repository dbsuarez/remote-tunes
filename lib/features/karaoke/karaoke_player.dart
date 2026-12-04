/// The karaoke screen: the words of the song, big, with the one being sung lit word by word, and the controls along the
/// bottom. It turns to landscape when the phone is turned; the rest of the app stays upright.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/screen_awake.dart';
import 'karaoke_engine.dart';
import 'karaoke_library.dart' show songNameOf;
import 'karaoke_session.dart';
import 'lyric_stage.dart';
import 'midi_file.dart';
import 'stage_backdrop.dart';
import 'soundfont_store.dart';

class KaraokePlayerScreen extends StatefulWidget {
  const KaraokePlayerScreen({super.key, required this.path, required this.engine, required this.store, this.bytes, this.songs = const [], this.pickFile});

  final String path;

  /// The songs of the library, for the list that slides in on the full screen (a tap on one plays it).
  final List<String> songs;

  /// Chooses a picture or video file for behind the words.
  final Future<String?> Function(Set<String> extensions, String title)? pickFile;
  final KaraokeEngine engine;
  final SoundfontStore store;

  /// The file's bytes when they are already in hand (tests); otherwise they are read from [path].
  final Uint8List? bytes;

  @override
  State<KaraokePlayerScreen> createState() => _KaraokePlayerScreenState();
}

class _KaraokePlayerScreenState extends State<KaraokePlayerScreen> {
  KaraokeSession? _session;
  late String _path = widget.path;
  String? _error;
  final _position = ValueNotifier<int>(0);
  List<StageLine> _stageLines = const [];
  bool _full = false;
  StageBackdrop _backdrop = const StageBackdrop();
  final _awake = Completer<void>();
  bool _dragging = false;
  double _dragValue = 0;

  @override
  void initState() {
    super.initState();
    // The app is upright; this screen may be turned.
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    unawaited(ScreenAwake.during(() => _awake.future));
    StageBackdrop.load().then((b) {
      if (mounted) setState(() => _backdrop = b);
    });
    _open();
  }

  Future<void> _open() async {
    try {
      final bytes = (_path == widget.path ? widget.bytes : null) ?? await File(_path).readAsBytes();
      final file = MidiFile.parse(Uint8List.fromList(bytes), fallbackTitle: songNameOf(_path));
      if (!mounted) return;
      final session = KaraokeSession(engine: widget.engine, file: file);
      // The words with the time each is sung in the song (not in ticks, which follow the speed).
      _stageLines = [
        for (final l in file.lines) StageLine([for (final w in l.words) StageWord((file.secondsAt(w.tick) * 1000).round(), w.text)]),
      ];
      _position.value = 0;
      session.addListener(() => _position.value = (file.secondsAt(session.tick) * 1000).round());
      setState(() => _session = session);
      await session.start(await widget.store.choice());
    } on MidiFormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'That song could not be opened.');
    }
  }

  /// Plays another song of the list, here and now.
  Future<void> _switchTo(String path) async {
    if (path == _path) return;
    final old = _session;
    setState(() {
      _session = null;
      _path = path;
      _error = null;
    });
    try {
      await widget.engine.stop();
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
    if (_full) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _position.dispose();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    final s = _session;
    if (s != null) unawaited(widget.engine.stop().catchError((_) {}));
    s?.dispose();
    if (!_awake.isCompleted) _awake.complete();
    super.dispose();
  }

  static String _clock(double seconds) {
    final s = seconds.round().clamp(0, 1 << 30);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setFull(false);
      },
      child: _full ? _fullScreen(context, session) : _normal(context, session),
    );
  }

  /// Only the words, over the background.
  Widget _fullScreen(BuildContext context, KaraokeSession? session) {
    final ready = session != null && !session.loading && session.error == null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          LyricStage(
            lines: ready ? _stageLines : const [],
            position: _position,
            backdrop: _backdrop,
            onBackdrop: (b) {
              setState(() => _backdrop = b);
              b.save();
            },
            onClose: () => _setFull(false),
            title: session?.file.title ?? songNameOf(_path),
            emptyText: ready ? 'This song has no words in it.' : '',
            pickFile: widget.pickFile,
            songsPanel: widget.songs.isEmpty
                ? null
                : (ctx, close) => _SongsPanel(
                      songs: widget.songs,
                      current: _path,
                      onPick: (path) {
                        close();
                        _switchTo(path);
                      },
                    ),
            controls: ready ? _stageControls(context, session) : null,
          ),
          if (_error == null && (session == null || session.loading))
            const IgnorePointer(child: Center(child: CircularProgressIndicator())),
          if ((_error ?? session?.error) != null)
            Center(child: Padding(padding: const EdgeInsets.all(24), child: Text((_error ?? session?.error)!, key: const Key('karaoke-error'), textAlign: TextAlign.center))),
        ],
      ),
    );
  }

  /// What the bar of the full screen holds besides its buttons: play, speed and key.
  Widget _stageControls(BuildContext context, KaraokeSession s) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final play = IconButton.filled(
            key: const Key('karaoke-play'),
            tooltip: s.playing ? 'Pause' : 'Play',
            onPressed: s.togglePlay,
            icon: Icon(s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          );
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
          return MediaQuery.sizeOf(context).width >= 600
              ? Row(children: [play, Expanded(child: tempo), Expanded(child: key)])
              : Column(children: [play, tempo, key]);
        },
      );

  Widget _normal(BuildContext context, KaraokeSession? session) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 44,
        title: Text(session?.file.title ?? songNameOf(_path), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(key: const Key('karaoke-full'), tooltip: 'Full screen', icon: const Icon(Icons.fullscreen_rounded), onPressed: session == null ? null : () => _setFull(true)),
          if (session != null && session.file.artist.isNotEmpty)
            Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text(session.file.artist, style: Theme.of(context).textTheme.bodySmall))),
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
    final lines = s.file.lines;
    if (lines.isEmpty) {
      return Center(child: Text('This song has no words in it.', key: const Key('karaoke-nowords'), style: theme.textTheme.titleMedium));
    }
    final at = s.lineIndex;
    String? text(int i) => i >= 0 && i < lines.length ? lines[i].text : null;
    final big = wide ? 34.0 : 26.0;
    final small = wide ? 20.0 : 16.0;
    Widget dim(String? t) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
          child: Text(t ?? '', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: small, color: Colors.white38)),
        );
    Widget current() {
      if (at < 0) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(lines.first.text, key: const Key('karaoke-current'), textAlign: TextAlign.center, maxLines: 3, style: TextStyle(fontSize: big, color: Colors.white54, fontWeight: FontWeight.w600)),
        );
      }
      final sung = s.wordsSung(at);
      final words = lines[at].words;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text.rich(
          key: const Key('karaoke-current'),
          TextSpan(children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(text: words[i].text, style: TextStyle(color: i < sung ? theme.colorScheme.primary : Colors.white)),
          ]),
          textAlign: TextAlign.center,
          maxLines: 3,
          style: TextStyle(fontSize: big, fontWeight: FontWeight.w700, height: 1.25),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Column(
            key: ValueKey(at),
            mainAxisSize: MainAxisSize.min,
            children: [
              dim(text(at - 1)),
              const SizedBox(height: 10),
              current(),
              const SizedBox(height: 10),
              dim(text(at + 1)),
              if (!wide) dim(text(at + 2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, KaraokeSession s, bool wide) {
    final f = s.file;
    final total = f.totalSeconds;
    final shownValue = _dragging ? _dragValue : s.tick.toDouble();
    final position = Row(
      children: [
        SizedBox(width: 44, child: Text(_clock(f.secondsAt(shownValue.round())), key: const Key('karaoke-time'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)),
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
        SizedBox(width: 44, child: Text(_clock(total), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
    final transport = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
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
    return Material(
      color: Colors.black26,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: wide
              ? Row(
                  children: [
                    Expanded(flex: 5, child: Column(mainAxisSize: MainAxisSize.min, children: [position, transport])),
                    Expanded(flex: 4, child: Column(mainAxisSize: MainAxisSize.min, children: [tempo, key])),
                  ],
                )
              : Column(mainAxisSize: MainAxisSize.min, children: [position, transport, tempo, key]),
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
  }) =>
      _LiveSlider(label: label, valueText: valueText, sliderKey: sliderKey, value: value, min: min, max: max, divisions: divisions, onEnd: onEnd, reset: reset, resetKey: resetKey);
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
  });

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
    final text = _held == null ? widget.valueText : (widget.max <= 2.5 ? '${v.toStringAsFixed(2)}×' : (v.round() > 0 ? '+${v.round()}' : '${v.round()}'));
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          SizedBox(width: 44, child: Text(widget.label, style: Theme.of(context).textTheme.bodySmall)),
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
            decoration: InputDecoration(
              hintText: 'Search ${widget.songs.length} songs',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
            ),
            onChanged: (v) => setState(() => _words = v),
          ),
        ),
        Expanded(
          child: ListView.builder(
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
