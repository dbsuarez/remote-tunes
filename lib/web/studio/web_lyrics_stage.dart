/// The full-screen lyrics of the web studio: only the words over a background (the same view as the phone's karaoke and
/// sideways player), with a bar on tap for play, previous, next, the queue and the background.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/protocol/library_models.dart';
import '../../core/session/playback_session.dart';
import '../../features/karaoke/lyric_stage.dart';
import '../../features/karaoke/stage_backdrop.dart';
import '../../features/karaoke/stage_lyrics.dart';
import '../../features/music/opens_at_playing.dart';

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

class _WebLyricsStageState extends State<WebLyricsStage> with StageBackdropHolder<WebLyricsStage> {
  @override
  bool get backdropForPlayer => true;

  final _words = StageLyricsFollower();

  @override
  void initState() {
    super.initState();
    _words.addListener(_wordsChanged);
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _wordsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<PlaybackSession>(
          valueListenable: widget.live,
          builder: (context, s, _) {
            _words.follow(s);
            final p = s.state;
            return LyricStage(
              lines: _words.lines,
              position: _words.position,
              backdrop: backdrop,
              portrait: isUpright,
              onBackdrop: changeBackdrop,
              onBackdropSettings: reloadBackdrop,
              onClose: () => Navigator.of(context).maybePop(),
              cover: s.art(p.songId, size: 320),
              introTitle: p.title,
              introArtist: p.artist,
              title: _words.timed || _words.lines.isEmpty ? p.title : '${p.title} · the words have no times, so they are only roughly in time',
              emptyText: _words.loading ? 'Looking for the words…' : (p.songId == null ? 'Nothing is playing.' : 'No words found for this song.'),
              songsLabel: 'Queue',
              songsPanel: (ctx, close) => _QueueList(live: widget.live, onPicked: close),
              transport: ValueListenableBuilder<PlaybackSession>(
                valueListenable: widget.live,
                builder: (context, s, _) => Row(
                  mainAxisSize: MainAxisSize.min,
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
          return OpensAtPlaying(
            count: q.items.length,
            current: q.items.indexWhere((e) => e.isCurrent),
            rowHeight: 64,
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
