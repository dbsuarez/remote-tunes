import 'package:flutter/material.dart';

import '../../core/widgets/night_shell.dart';
import 'ambience_models.dart';

/// A nearly black screen for a dark room: the time, what is playing, and (after a tap) pause and stop.
/// The screen stays on and as dim as the phone allows, which also keeps a bedtime start on time.
class AmbienceNightScreen extends StatelessWidget {
  const AmbienceNightScreen({super.key, required this.controls, this.nextStart, this.now});

  final AmbienceControls controls;

  /// When the bedtime schedule will start next, or null.
  final DateTime? Function()? nextStart;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) => NightShell(
        listenable: controls,
        now: now,
        builder: (context, night) {
          final s = controls.state;
          final next = nextStart?.call();
          final left = s.secondsLeft;
          final line = s.playing
              ? [s.mixName ?? '${s.active.length} sounds', if (left != null) '${(left / 60).ceil()} min left'].join(' · ')
              : next != null
                  ? 'Starts at ${TimeOfDay.fromDateTime(next).format(context)}'
                  : 'Silent';
          return [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(line, key: const Key('night-line'), textAlign: TextAlign.center, style: const TextStyle(color: NightHelper.dim)),
            ),
            const SizedBox(height: 40),
            night.controls(
              height: 64,
              buttons: () => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  night.button('night-play', s.playing ? 'Pause' : 'Play', s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      s.active.isEmpty ? null : () => night.run(s.playing ? controls.pause : controls.play)),
                  const SizedBox(width: 24),
                  night.button('night-stop', 'Stop', Icons.stop_rounded, () => night.run(controls.stop)),
                  const SizedBox(width: 24),
                  night.button('night-leave', 'Leave night mode', Icons.close_rounded, () => Navigator.of(context).pop(), size: 32),
                ],
              ),
            ),
          ];
        },
      );
}
