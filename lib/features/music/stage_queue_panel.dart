import 'package:flutter/material.dart';

import '../../core/protocol/library_models.dart';
import '../../core/session/playback_session.dart';
import 'opens_at_playing.dart';
import 'song_art.dart';

/// The queue, to slide in over the full-screen lyrics (upright and sideways): the picture of each song, and the one playing marked;
/// a tap plays that song.
class StageQueuePanel extends StatefulWidget {
  const StageQueuePanel({super.key, required this.session, required this.onPicked});

  final PlaybackSession session;
  final VoidCallback onPicked;

  @override
  State<StageQueuePanel> createState() => _StageQueuePanelState();
}

class _StageQueuePanelState extends State<StageQueuePanel> {
  late final Future<QueueSnapshot> _queue = widget.session.source.loadQueue();

  @override
  Widget build(BuildContext context) => FutureBuilder<QueueSnapshot>(
        future: _queue,
        builder: (context, snap) {
          final q = snap.data;
          if (q == null) return const Center(child: CircularProgressIndicator());
          return OpensAtPlaying(
            count: q.items.length,
            current: q.items.indexWhere((e) => e.isCurrent),
            rowHeight: 64,
            itemBuilder: (context, i) {
              final it = q.items[i];
              return ListTile(
                key: ValueKey('land-queue-${it.queueItemId}'),
                dense: true,
                selected: it.isCurrent,
                leading: SongArt(source: widget.session.source, songId: it.song.id, overlayIcon: it.isCurrent ? Icons.graphic_eq_rounded : null),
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
