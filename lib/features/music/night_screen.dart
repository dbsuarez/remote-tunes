import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/session/playback_session.dart';
import '../../core/widgets/night_shell.dart';

/// A nearly black screen for a dark room while music plays: the time, the song, what is left of the
/// sleep timer, and (after a tap) the play buttons. The screen stays on and as dim as the phone allows.
class MusicNightScreen extends StatelessWidget {
  const MusicNightScreen({super.key, required this.session, this.now});

  /// The player as it is now (a new one each time something changes).
  final ValueListenable<PlaybackSession> session;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) => NightShell(
        listenable: session,
        now: now,
        builder: (context, night) {
          final current = session.value;
          final p = current.state;
          final song = [p.title, if (p.artist.isNotEmpty) p.artist].where((t) => t.isNotEmpty).join(' · ');
          final left = p.sleepTimerSeconds;
          final timer = p.sleepAfterSong ? 'Pauses after this song' : (left > 0 ? 'Sleep timer: ${(left / 60).ceil()} min left' : null);
          final can = current.enabled;
          return [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(song.isEmpty ? 'Nothing playing' : song,
                  key: const Key('night-line'), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: NightHelper.dim)),
            ),
            if (timer != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(timer, key: const Key('night-timer'), style: const TextStyle(color: NightHelper.dim, fontSize: 12)),
              ),
            const SizedBox(height: 32),
            night.controls(
              height: 120,
              buttons: () => Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      night.button('night-previous', 'Previous', Icons.skip_previous_rounded, can ? () => night.run(current.previous) : null),
                      const SizedBox(width: 24),
                      night.button('night-play', p.isPlaying ? 'Pause' : 'Play', p.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, can ? () => night.run(current.toggle) : null, size: 44),
                      const SizedBox(width: 24),
                      night.button('night-next', 'Next', Icons.skip_next_rounded, can ? () => night.run(current.next) : null),
                    ],
                  ),
                  const SizedBox(height: 8),
                  night.button('night-leave', 'Leave the night screen', Icons.close_rounded, () => Navigator.of(context).pop(), size: 28),
                ],
              ),
            ),
          ];
        },
      );
}
