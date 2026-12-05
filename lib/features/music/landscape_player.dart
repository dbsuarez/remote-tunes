/// Now Playing turned on its side: the cover on the left half and the controls on the right. The lyrics can take the
/// place of the cover (with a background behind them), and fill the whole screen. The phone turned sideways opens it by
/// itself (when the setting is on), or the button on the cover does.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/haptics.dart';
import '../../core/lyrics/lrc.dart';
import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import '../../core/session/playback_session.dart';
import '../../core/widgets/haptic_button.dart';
import '../../core/widgets/playback_widgets.dart';
import '../karaoke/lyric_stage.dart';
import '../karaoke/stage_backdrop.dart';
import 'now_playing_controls.dart';

/// Tells when the phone is turned on its side or stood up again, from its accelerometer. A turn counts only when it
/// has lasted a moment, so a shake does not open anything. Lying flat says nothing.
class TiltWatcher {
  TiltWatcher({Stream<(double, double, double)>? samples, this.hold = const Duration(milliseconds: 600), required this.onChange}) : _injected = samples;

  final Stream<(double, double, double)>? _injected;

  /// Where the readings come from by default (the phone's accelerometer; tests replace it with nothing).
  static Stream<(double, double, double)> Function() sensor =
      () => accelerometerEventStream(samplingPeriod: SensorInterval.normalInterval).map((e) => (e.x, e.y, e.z));

  late final Stream<(double, double, double)> _samples = _injected ?? sensor();

  /// How long a position must last.
  final Duration hold;

  /// True: on its side; false: upright.
  final void Function(bool sideways) onChange;

  StreamSubscription<(double, double, double)>? _sub;
  bool? _now; // what was told
  bool? _candidate;
  DateTime? _since;

  /// Only the phone has the sensor (a test or a browser does not), and the stream is not asked for before then.
  void start() {
    if (_injected == null && defaultTargetPlatform != TargetPlatform.android) return;
    _sub ??= _samples.listen(_sample, onError: (_) {});
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _candidate = null;
  }

  /// What one reading says: true on its side, false upright, null flat or in between.
  static bool? classify(double x, double y, double z) {
    if (z.abs() > 8) return null;
    if (x.abs() > 6.5 && y.abs() < 5) return true;
    if (y > 6.5 && x.abs() < 5) return false;
    return null;
  }

  void _sample((double, double, double) s) {
    final c = classify(s.$1, s.$2, s.$3);
    if (c == null || c == _now) {
      _candidate = null;
      return;
    }
    final at = DateTime.now();
    if (c != _candidate) {
      _candidate = c;
      _since = at;
      return;
    }
    if (at.difference(_since!) >= hold) {
      _now = c;
      _candidate = null;
      onChange(c);
    }
  }
}

class LandscapePlayer extends StatefulWidget {
  const LandscapePlayer({super.key, required this.live, required this.onClose});

  /// The player as it is now (changes as the song goes on).
  final ValueNotifier<PlaybackSession> live;
  final VoidCallback onClose;

  @override
  State<LandscapePlayer> createState() => _LandscapePlayerState();
}

class _LandscapePlayerState extends State<LandscapePlayer> with StageBackdropHolder<LandscapePlayer> {
  @override
  bool get backdropForPlayer => true;

  bool _lyricsOn = false;
  bool _full = false;
  List<StageLine> _lines = const [];
  bool _timed = true;
  bool _lyricsLoading = false;
  int? _lyricsFor;
  final _position = ValueNotifier<int>(0);
  Timer? _clock;
  int _baseMs = 0;
  DateTime _baseAt = DateTime.now();
  int _lastSecond = -1;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _clock = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _position.value = _baseMs + (_playing ? DateTime.now().difference(_baseAt).inMilliseconds : 0);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _position.dispose();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Follows the song's own position (it comes about once a second); the clock fills in between.
  void _follow(PlaybackSession s) {
    final p = s.state;
    if (p.positionSeconds != _lastSecond || p.isPlaying != _playing) {
      _lastSecond = p.positionSeconds;
      _baseMs = p.positionSeconds * 1000;
      _baseAt = DateTime.now();
      _playing = p.isPlaying;
      _position.value = _baseMs;
    }
    final id = p.songId;
    // After this frame: it changes what is drawn.
    if (_lyricsOn && id != null && id > 0 && id != _lyricsFor && !_lyricsLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_lyricsLoading && id != _lyricsFor) _loadLyrics(s, id);
      });
    }
  }

  Future<void> _loadLyrics(PlaybackSession s, int id) async {
    _lyricsFor = id;
    setState(() {
      _lyricsLoading = true;
      _lines = const [];
    });
    List<StageLine> lines = const [];
    var timed = true;
    try {
      final l = await s.lyrics(id);
      if (l.synced.isNotEmpty) {
        lines = [for (final x in parseLrc(l.synced)) if (x.text.isNotEmpty) StageLine.whole(x.ms, x.text)];
      } else if (l.plain.trim().isNotEmpty) {
        // Not timed: the lines are spread over the song, which is only a guess.
        final rows = l.plain.split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        final total = (s.state.durationSeconds > 0 ? s.state.durationSeconds : rows.length * 4) * 1000;
        lines = [for (var i = 0; i < rows.length; i++) StageLine.whole((total * i / rows.length).round(), rows[i])];
        timed = false;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _lines = lines;
      _timed = timed;
      _lyricsLoading = false;
    });
  }

  void _toggleLyrics() {
    setState(() {
      _lyricsOn = !_lyricsOn;
      if (!_lyricsOn) _full = false;
      _lyricsFor = _lyricsOn ? null : _lyricsFor;
    });
    _turnable();
  }

  /// The full-screen lyrics follow the phone when it is turned (upright has its own layout and background); the rest of this
  /// screen is for sideways only.
  void _setFull(bool on) {
    setState(() => _full = on);
    _turnable();
  }

  void _turnable() => SystemChrome.setPreferredOrientations(_full
      ? const [DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
      : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);

  Widget _stage(PlaybackSession s, {required bool embedded}) {
    final p = s.state;
    return LyricStage(
      embedded: embedded,
      lines: _lines,
      position: _position,
      backdrop: backdrop,
      portrait: isUpright,
      onBackdrop: changeBackdrop,
      onBackdropSettings: reloadBackdrop,
      pickFile: backdropPickerFor(context),
      onClose: () => _setFull(false),
      onExpand: () => _setFull(true),
      title: p.title,
      emptyText: _lyricsLoading ? 'Looking for the words…' : 'No words found for this song.',
      songsLabel: 'Queue',
      songsPanel: (ctx, close) => _QueuePanel(session: s, onPicked: close),
      transport: ValueListenableBuilder<PlaybackSession>(
        valueListenable: widget.live,
        builder: (context, s, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(tooltip: 'Previous', onPressed: s.enabled ? s.previous : null, icon: const Icon(Icons.skip_previous_rounded)),
            IconButton.filled(
              key: const Key('land-stage-play'),
              tooltip: s.state.isPlaying ? 'Pause' : 'Play',
              onPressed: s.enabled ? s.toggle : null,
              icon: Icon(s.state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            IconButton(tooltip: 'Next', onPressed: s.enabled ? s.next : null, icon: const Icon(Icons.skip_next_rounded)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setFull(false);
      },
      child: ValueListenableBuilder<PlaybackSession>(
        valueListenable: widget.live,
        builder: (context, s, _) {
          _follow(s);
          if (_full) return Scaffold(backgroundColor: Colors.black, body: _stage(s, embedded: false));
          final p = s.state;
          final theme = Theme.of(context);
          final enabled = s.enabled;
          final primary = theme.colorScheme.primary;
          final hasSong = p.songId != null && p.songId! > 0;
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final side = box.biggest.shortestSide;
                          return Center(
                            child: _lyricsOn
                                ? ClipRRect(
                                    key: const Key('land-lyrics'),
                                    borderRadius: BorderRadius.circular(20),
                                    child: SizedBox(width: box.maxWidth, height: box.maxHeight, child: _stage(s, embedded: true)),
                                  )
                                : SizedBox(
                                    key: const Key('land-cover'),
                                    width: side,
                                    height: side,
                                    child: s.art(hasSong ? p.songId : null, size: side, radius: 20),
                                  ),
                          );
                        },
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 20, 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(p.title.isEmpty ? 'Nothing playing' : p.title,
                              key: const Key('land-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.headlineSmall?.copyWith(color: primary, fontWeight: FontWeight.w700)),
                          if (p.artist.isNotEmpty) Text(p.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          _Seek(session: s, enabled: enabled),
                          TransportControls(
                            canSkip: p.canSkip,
                            isPlaying: p.isPlaying,
                            enabled: enabled,
                            onPrevious: s.previous,
                            onToggle: s.toggle,
                            onNext: s.next,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              HapticButton(
                                kind: HapticKind.selection,
                                tooltip: p.favorite ? 'Remove from favorites' : 'Add to favorites',
                                onPressed: enabled && hasSong ? () => s.setFavorite(p.songId!, !p.favorite) : null,
                                icon: Icon(p.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: p.favorite ? primary : null),
                              ),
                              HapticButton(
                                kind: HapticKind.selection,
                                tooltip: p.shuffleEnabled ? 'Shuffle is on' : 'Shuffle is off',
                                onPressed: enabled ? () => s.setShuffle(!p.shuffleEnabled) : null,
                                icon: Icon(Icons.shuffle_rounded, color: p.shuffleEnabled ? primary : null),
                              ),
                              HapticButton(
                                kind: HapticKind.selection,
                                tooltip: 'Repeat: ${p.repeatMode.label}',
                                onPressed: enabled
                                    ? () => s.setRepeat(switch (p.repeatMode) {
                                          RepeatMode.off => RepeatMode.queue,
                                          RepeatMode.queue => RepeatMode.one,
                                          RepeatMode.one => RepeatMode.off,
                                        })
                                    : null,
                                icon: Icon(p.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: p.repeatMode == RepeatMode.off ? null : primary),
                              ),
                              IconButton(
                                key: const Key('land-lyrics-button'),
                                tooltip: _lyricsOn ? 'Show the cover' : 'Show the lyrics',
                                onPressed: hasSong ? _toggleLyrics : null,
                                icon: Icon(Icons.lyrics_rounded, color: _lyricsOn ? primary : null),
                              ),
                              VolumeButton(volume: p.volume, enabled: enabled, onChanged: s.setVolume),
                              IconButton(key: const Key('land-close'), tooltip: 'Back to upright', onPressed: widget.onClose, icon: const Icon(Icons.screen_rotation_alt_rounded)),
                            ],
                          ),
                          if (_lyricsOn && !_timed && _lines.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text('These words have no times, so they are only roughly in time.', key: const Key('land-untimed'), style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The position of the song: the time, the bar, the length.
class _Seek extends StatelessWidget {
  const _Seek({required this.session, required this.enabled});

  final PlaybackSession session;
  final bool enabled;

  static String _clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = session.state;
    final total = p.durationSeconds <= 0 ? 1 : p.durationSeconds;
    return Row(
      children: [
        SizedBox(width: 40, child: Text(_clock(p.positionSeconds), style: Theme.of(context).textTheme.bodySmall)),
        Expanded(
          child: Slider(
            key: const Key('land-seek'),
            value: p.positionSeconds.clamp(0, total).toDouble(),
            max: total.toDouble(),
            onChanged: enabled && p.canSeek && p.durationSeconds > 0 ? (v) => session.seek(v.round()) : null,
          ),
        ),
        SizedBox(width: 40, child: Text(_clock(p.durationSeconds), textAlign: TextAlign.end, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }
}

/// The queue, to slide in over the full-screen lyrics: a tap plays that song.
class _QueuePanel extends StatefulWidget {
  const _QueuePanel({required this.session, required this.onPicked});

  final PlaybackSession session;
  final VoidCallback onPicked;

  @override
  State<_QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<_QueuePanel> {
  late final Future<QueueSnapshot> _queue = widget.session.source.loadQueue();

  @override
  Widget build(BuildContext context) => FutureBuilder<QueueSnapshot>(
        future: _queue,
        builder: (context, snap) {
          final q = snap.data;
          if (q == null) return const Center(child: CircularProgressIndicator());
          return ListView.builder(
            itemCount: q.items.length,
            itemBuilder: (context, i) {
              final it = q.items[i];
              return ListTile(
                key: ValueKey('land-queue-${it.queueItemId}'),
                dense: true,
                selected: it.isCurrent,
                leading: Icon(it.isCurrent ? Icons.graphic_eq_rounded : Icons.music_note_rounded),
                title: Text(it.song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(it.song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  widget.session.source.playQueueItem(it.queueItemId);
                  widget.onPicked();
                },
              );
            },
          );
        },
      );
}
