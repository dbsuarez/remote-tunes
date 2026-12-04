/// The full-screen lyrics of the web studio: only the words over a background (the same view as the phone's karaoke and
/// sideways player), with a bar on tap for play, previous, next, the queue and the background.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/lyrics/lrc.dart';
import '../../core/protocol/library_models.dart';
import '../../core/session/playback_session.dart';
import '../../features/karaoke/lyric_stage.dart';
import '../../features/karaoke/stage_backdrop.dart';

/// The player as it is now, told to listeners each time it is updated (also when it is the same object that changed, as the
/// cloud player is: a plain value notifier says nothing then, and the words would stand still).
class LiveSession extends ChangeNotifier implements ValueListenable<PlaybackSession> {
  LiveSession(this._value);

  PlaybackSession _value;

  @override
  PlaybackSession get value => _value;

  void update(PlaybackSession session) {
    _value = session;
    notifyListeners();
  }
}

class WebLyricsStage extends StatefulWidget {
  const WebLyricsStage({super.key, required this.live});

  /// The player as it is now (it changes as the song goes on).
  final ValueListenable<PlaybackSession> live;

  @override
  State<WebLyricsStage> createState() => _WebLyricsStageState();
}

class _WebLyricsStageState extends State<WebLyricsStage> {
  StageBackdrop _backdrop = const StageBackdrop();
  List<StageLine> _lines = const [];
  bool _timed = true;
  bool _loading = false;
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
    StageBackdrop.load().then((b) {
      if (mounted) setState(() => _backdrop = b);
    });
    _clock = Timer.periodic(const Duration(milliseconds: 150), (_) {
      _position.value = _baseMs + (_playing ? DateTime.now().difference(_baseAt).inMilliseconds.clamp(0, 1500) : 0);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _position.dispose();
    super.dispose();
  }

  /// Follows the position of the song (reported about once a second); the clock fills in between.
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
    if (id != null && id > 0 && id != _lyricsFor && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && id != _lyricsFor && !_loading) _load(s, id);
      });
    }
  }

  Future<void> _load(PlaybackSession s, int id) async {
    _lyricsFor = id;
    setState(() {
      _loading = true;
      _lines = const [];
    });
    var lines = <StageLine>[];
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
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<PlaybackSession>(
          valueListenable: widget.live,
          builder: (context, s, _) {
            _follow(s);
            final p = s.state;
            return LyricStage(
              lines: _lines,
              position: _position,
              backdrop: _backdrop,
              onBackdrop: (b) {
                setState(() => _backdrop = b);
                b.save();
              },
              onClose: () => Navigator.of(context).maybePop(),
              title: _timed || _lines.isEmpty ? p.title : '${p.title} · the words have no times, so they are only roughly in time',
              emptyText: _loading ? 'Looking for the words…' : (p.songId == null ? 'Nothing is playing.' : 'No words found for this song.'),
              songsLabel: 'Queue',
              songsPanel: (ctx, close) => _QueueList(live: widget.live, onPicked: close),
              controls: ValueListenableBuilder<PlaybackSession>(
                valueListenable: widget.live,
                builder: (context, s, _) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(key: const Key('web-stage-previous'), tooltip: 'Previous', onPressed: s.enabled ? s.previous : null, icon: const Icon(Icons.skip_previous_rounded)),
                    IconButton.filled(
                      key: const Key('web-stage-play'),
                      tooltip: s.state.isPlaying ? 'Pause' : 'Play',
                      onPressed: s.enabled ? s.toggle : null,
                      icon: Icon(s.state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    ),
                    IconButton(key: const Key('web-stage-next'), tooltip: 'Next', onPressed: s.enabled ? s.next : null, icon: const Icon(Icons.skip_next_rounded)),
                  ],
                ),
              ),
            );
          },
        ),
      );
}

/// The queue that slides in over the words: a tap plays that song.
class _QueueList extends StatefulWidget {
  const _QueueList({required this.live, required this.onPicked});

  final ValueListenable<PlaybackSession> live;
  final VoidCallback onPicked;

  @override
  State<_QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<_QueueList> {
  late final Future<QueueSnapshot> _queue = widget.live.value.source.loadQueue();

  @override
  Widget build(BuildContext context) => FutureBuilder<QueueSnapshot>(
        future: _queue,
        builder: (context, snap) {
          final q = snap.data;
          if (q == null) return const Center(child: CircularProgressIndicator());
          if (q.items.isEmpty) return const Center(child: Text('The queue is empty.'));
          return ListView.builder(
            itemCount: q.items.length,
            itemBuilder: (context, i) {
              final it = q.items[i];
              return ListTile(
                key: ValueKey('web-stage-queue-${it.queueItemId}'),
                dense: true,
                selected: it.isCurrent,
                leading: Icon(it.isCurrent ? Icons.graphic_eq_rounded : Icons.music_note_rounded),
                title: Text(it.song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(it.song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  widget.live.value.source.playQueueItem(it.queueItemId);
                  widget.onPicked();
                },
              );
            },
          );
        },
      );
}
