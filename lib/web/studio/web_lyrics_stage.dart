/// The full-screen lyrics of the web studio: only the words over a background (the same view as the phone's karaoke and
/// sideways player), with a bar on tap for play, previous, next, the queue and the background.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/session/playback_session.dart';
import '../../features/karaoke/lyric_stage.dart';
import '../../features/karaoke/stage_backdrop.dart';
import '../../features/karaoke/stage_lyrics.dart';
import '../../features/music/stage_queue_panel.dart';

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
              songsPanel: (ctx, close) => StageQueuePanel(session: widget.live.value, onPicked: close, cover: (id, playing) => _rowCover(widget.live.value, id, playing)),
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

/// A row's picture in that queue, marked when it is the song playing.
Widget _rowCover(PlaybackSession session, int songId, bool playing) => SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        fit: StackFit.expand,
        children: [
          session.art(songId, size: 40, radius: 4),
          if (playing) const ColoredBox(color: Color(0x99000000), child: Icon(Icons.graphic_eq_rounded, color: Colors.white)),
        ],
      ),
    );
